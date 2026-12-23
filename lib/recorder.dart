// SPDX-License-Identifier: GPL-3.0-only
/// Runs gpu-screen-recorder, a program of its own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'capture_files.dart';
import 'wayland_socket.dart';

const recorderProgram = '/usr/bin/gpu-screen-recorder';

/// Something to record sound from. What plays has a source of its own, which
/// the recorder calls a monitor.
class AudioSource {
  const AudioSource(this.id, this.name);
  final String id;
  final String name;
  bool get system => id.endsWith('.monitor');
}

/// What the recorder prints: `id|name` on each line. The system's defaults are
/// left out, because they may become another device during a recording.
List<AudioSource> readAudioSources(String output) => [
  for (final line in const LineSplitter().convert(output))
    if (line.indexOf('|') case final bar when bar > 0)
      if (line.substring(0, bar) case final id when !id.startsWith('default_'))
        AudioSource(
          id,
          line.substring(bar + 1).replaceFirst(RegExp('^Monitor of '), ''),
        ),
];

/// The source that [chosen] names, or that belongs to the default device
/// ([name], [description]) when nothing was chosen. Null when it is not there:
/// another one is never taken in its place.
AudioSource? findSource(
  List<AudioSource> sources, {
  required bool system,
  required String chosen,
  String? name,
  String? description,
}) {
  final all = sources.where((s) => s.system == system);
  if (chosen.isNotEmpty) return all.where((s) => s.id == chosen).firstOrNull;
  if (name == null || name.isEmpty) return null;
  final byName = all
      .where((s) => s.id == (system ? '$name.monitor' : name))
      .firstOrNull;
  if (byName != null) return byName;
  final same = all.where((s) => s.name == description).toList();
  return same.length == 1 ? same.single : null;
}

class RecordingPlan {
  const RecordingPlan({
    this.monitor,
    this.region,
    this.system,
    this.microphone,
    required this.pointer,
    required this.file,
  }) : assert((monitor == null) != (region == null));

  final String? monitor;

  /// As `WxH+X+Y`, over all monitors.
  final String? region;

  /// Ids of [AudioSource]s. Both together end up in one track, as heard
  /// in a live test.
  final String? system, microphone;
  final bool pointer;
  final String file;

  List<String> get arguments => [
    '-w',
    monitor ?? 'region',
    if (region case final region?) ...['-region', region],
    '-c',
    'mp4',
    '-f',
    '60',
    '-cursor',
    pointer ? 'yes' : 'no',
    if (system != null || microphone != null) ...[
      '-a',
      [
        for (final id in [?system, ?microphone]) 'device:$id',
      ].join('|'),
    ],
    // The names of the audio devices do not belong in the video.
    '-exclude-metadata',
    'yes',
    '-v',
    'no',
    '-o',
    file,
  ];
}

typedef RecorderEnd = ({int code, String error});

abstract interface class RecorderRun {
  /// When the recorder is gone, by [stop] or by itself.
  Future<RecorderEnd> get done;

  /// Completes if the recorder says that the disk is full.
  Future<void> get full;

  /// Asks it to finish the file.
  void stop();

  /// Ends it at once, wherever it is in its file. Only the user asks for this.
  void force();
}

abstract interface class Recorder {
  /// Null when the recorder could not say.
  Future<List<AudioSource>?> sources();
  Future<RecorderRun> start(RecordingPlan plan);
  void dispose();
}

/// Starts the program in "$@" and becomes it. What stays beside it only waits
/// for the shell: when the shell goes away, in any manner, its end of the pipe
/// closes and the recorder gets the signal that makes it save. Text for a pipe
/// that nobody reads any more must not end it before that.
///
/// Exits with [signalsCode] when the program in "$1" is not there.
///
/// The text never changes and nothing is put into it.
const recorderKeeper =
    r'trap "" PIPE; [ -x "$1" ] || exit 125; exec 3<&0; '
    r'(cat <&3 >/dev/null 2>&1; kill -INT $$) >/dev/null 2>&1 & '
    r'exec "$@" </dev/null 3<&-';

/// Denial starts programs with these signals held back, and with SIGINT
/// ignored too. A program inherits that, so it would never hear of Stop.
const defaultSignals = '--default-signal=INT,TERM,USR1,USR2';

/// Becomes the program in "$@", but only if INT, TERM, USR1 and USR2 really
/// reach it now: an env that knows the option may still leave it held back.
///
/// cat inherits what the program will, and reads it in one piece. Line by line
/// the shell seeks back in between, and finds other lines there when a number
/// before them got longer.
const recorderSignals =
    r'seen= next=; set -f; for word in $(cat /proc/self/status 2>/dev/null); '
    r'do if [ "$next" ]; then next=; '
    r'case $word in *[!0-9a-fA-F]*|"") exit 125;; esac; '
    r'[ $((0x$word & 0x4a02)) -eq 0 ] || exit 125; seen=$seen.; fi; '
    r'case $word in SigBlk:|SigIgn:) next=1;; esac; done; '
    r'[ "$seen" = .. ] || exit 125; exec "$@"';

/// How a start ends when Stop could not work. env uses it for itself as well.
const signalsCode = 125;

/// What the shell gets to become [program] with [arguments].
List<String> recorderArguments(
  String program,
  List<String> arguments, {
  String env = '/usr/bin/env',
}) => [
  '-c',
  recorderKeeper,
  'rec',
  env,
  defaultSignals,
  '/bin/sh',
  '-c',
  recorderSignals,
  'rec',
  program,
  ...arguments,
];

class SystemRecorder implements Recorder {
  SystemRecorder(
    this.environment, {
    this.program = recorderProgram,
    this.proc = '/proc',
    this.env = '/usr/bin/env',
    this.shell = '/bin/sh',
  });
  final Map<String, String> environment;
  final String program, proc, env, shell;
  final _runs = <_Run>{};
  bool _disposed = false;

  Future<Map<String, String>> _environment() async {
    final display = await waylandDisplay(environment, proc: proc);
    if (display == null || _disposed) {
      throw const CaptureException(CaptureProblem.recorderStart);
    }
    // Its messages are read.
    return {'WAYLAND_DISPLAY': display, 'LC_ALL': 'C.UTF-8'};
  }

  @override
  Future<List<AudioSource>?> sources() async {
    try {
      final process = await Process.start(program, const [
        '--list-audio-devices',
      ], environment: await _environment());
      process.stdin.done.ignore();
      unawaited(process.stdin.close().catchError((_) {}));
      final timer = Timer(
        const Duration(seconds: 5),
        () => process.kill(ProcessSignal.sigkill),
      );
      try {
        final (output, _, code) = await (
          process.stdout
              .transform(const Utf8Decoder(allowMalformed: true))
              .join(),
          process.stderr.drain<void>(),
          process.exitCode,
        ).wait;
        return code == 0 ? readAudioSources(output) : null;
      } finally {
        timer.cancel();
      }
    } on Object {
      return null;
    }
  }

  @override
  Future<RecorderRun> start(RecordingPlan plan) async {
    final Process process;
    try {
      process = await Process.start(
        shell,
        recorderArguments(program, plan.arguments, env: env),
        environment: await _environment(),
      );
    } on ProcessException {
      throw const CaptureException(CaptureProblem.recorderStart);
    }
    final run = _Run(process);
    _runs.add(run);
    unawaited(run.done.whenComplete(() => _runs.remove(run)));
    if (_disposed) run.leave();
    return run;
  }

  /// Every recording ends and is saved.
  @override
  void dispose() {
    _disposed = true;
    for (final run in _runs.toList()) {
      run.leave();
    }
  }
}

class _Run implements RecorderRun {
  _Run(this._process) {
    _process.stdin.done.ignore();
    // Always read: a full pipe would stop the recorder.
    final read = Future.wait([
      _process.stdout.drain<void>().catchError((_) {}),
      _process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .forEach(_heard)
          .catchError((_) {}),
    ]);
    done = _process.exitCode.then((code) async {
      _exited = true;
      leave();
      await read.timeout(const Duration(seconds: 1), onTimeout: () => const []);
      return (code: code, error: _error);
    });
  }
  final Process _process;
  final _full = Completer<void>();
  var _error = '';
  bool _exited = false;

  void _heard(String text) {
    _error += text;
    if (_error.length > 8192) _error = _error.substring(_error.length - 8192);
    if (!_full.isCompleted && _error.contains('No space left on device')) {
      _full.complete();
    }
  }

  @override
  late final Future<RecorderEnd> done;
  @override
  Future<void> get full => _full.future;
  // Signals go to this child only, by its number, and never after its exit is
  // known here. Dart has no handle that outlives the number: a thread of the VM
  // collects the exit and tells this isolate a moment later. In between the
  // number is free, and in theory another process could already have it. Linux
  // hands numbers out in turn, so all others would have to be used first.
  // The helper of [recorderKeeper] has the same gap, and at the end of every
  // recording: it learns of the end only when [leave] closes the pipe, and then
  // sends its SIGINT to a number that is already free.
  @override
  void stop() {
    if (!_exited) _process.kill(ProcessSignal.sigint);
  }

  @override
  void force() {
    if (!_exited) _process.kill(ProcessSignal.sigkill);
  }

  void leave() => unawaited(_process.stdin.close().catchError((_) {}));
}
