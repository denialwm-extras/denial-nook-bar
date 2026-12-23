// SPDX-License-Identifier: GPL-3.0-only
/// A recording from start to end. It lives outside of the panel and of the
/// chip, so neither of them ends it by going away.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:denial_flutter_sdk/applications.dart' show runtimePathsProvider;
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'capture_controller.dart';
import 'capture_files.dart';
import 'capture_tools.dart';
import 'options.dart';
import 'recorder.dart';
import 'state.dart';

enum RecordingStep {
  idle,

  /// The panel leaves.
  preparing,

  /// The user drags an area.
  selecting,

  /// The recorder was asked to start.
  starting,

  /// The file is growing.
  recording,

  /// The recorder finishes the file.
  saving,
}

enum StopControl { warning, waiting, forcing, failed }

class RecordingState {
  const RecordingState({
    this.step = RecordingStep.idle,
    this.monitor,
    this.region,
    this.started,
    this.cancelled = false,
    this.slow = false,
    this.stopControl = StopControl.warning,
  });
  final RecordingStep step;

  /// Where the chip is, or null while there is none.
  final int? monitor;

  /// What is recorded, in the coordinates of the display layout. Null for a
  /// whole monitor.
  final Rect? region;
  final DateTime? started;

  /// Cancelled before it had started, and not gone yet.
  final bool cancelled;

  /// The recorder was told to end a while ago and is still there. It may be
  /// saving, or it may still record.
  final bool slow;
  final StopControl stopControl;

  bool get busy => step != RecordingStep.idle;

  RecordingState copy({
    RecordingStep? step,
    int? monitor,
    Rect? region,
    DateTime? started,
    bool? cancelled,
    bool? slow,
    StopControl? stopControl,
  }) => RecordingState(
    step: step ?? this.step,
    monitor: monitor ?? this.monitor,
    region: region ?? this.region,
    started: started ?? this.started,
    cancelled: cancelled ?? this.cancelled,
    slow: slow ?? this.slow,
    stopControl: stopControl ?? this.stopControl,
  );
}

/// The monitors on which the chip with Stop is really built right now.
class ChipPresence extends ChangeNotifier {
  final _shown = <Object, int>{};
  bool on(int monitor) => _shown.containsValue(monitor);

  void set(Object chip, int? monitor) {
    if (monitor == _shown[chip]) return;
    monitor == null ? _shown.remove(chip) : _shown[chip] = monitor;
    notifyListeners();
  }
}

final chipPresence = ChipPresence();

/// How long things may take.
class RecordingPace {
  const RecordingPace({
    this.look = const Duration(milliseconds: 100),
    this.start = const Duration(seconds: 30),
    this.chip = const Duration(seconds: 2),
    this.sources = const Duration(seconds: 3),
    this.ending = const Duration(seconds: 10),
    this.force = const Duration(seconds: 5),
  });

  /// Between two looks at whether the file grows.
  final Duration look;
  final Duration start;
  final Duration chip;

  /// Between two looks at whether the audio devices are still there.
  final Duration sources;

  /// Before it is said that the recorder has not ended yet. It goes on after
  /// that until it ends or the user forces it.
  final Duration ending;
  final Duration force;
}

final recordingPaceProvider = Provider<RecordingPace>(
  (_) => const RecordingPace(),
);

final recorderProvider = Provider<Recorder>((ref) {
  final recorder = SystemRecorder(ref.watch(runtimePathsProvider).environment);
  ref.onDispose(recorder.dispose);
  return recorder;
});

/// Null when the recorder could not say.
final audioSourcesProvider = FutureProvider.autoDispose<List<AudioSource>?>(
  (ref) => ref.watch(recorderProvider).sources(),
);

/// The outputs that can be recorded.
List<DisplayOutput> recordableOutputs(DisplayLayout? layout) => [
  ...?layout?.outputs.where((o) => !o.inputOnly && o.name.isNotEmpty),
];

/// What slurp printed, `x,y WxH`, as a rectangle over all monitors.
Rect regionRect(String area) {
  final n = [
    for (final m in RegExp(r'-?\d+').allMatches(area.replaceAll('x', ' ')))
      double.parse(m[0]!),
  ];
  return Rect.fromLTWH(n[0], n[1], n[2], n[3]);
}

/// The same for the recorder, `WxH+X+Y`.
String recorderRegion(Rect r) {
  String signed(double v) => '${v < 0 ? '' : '+'}${v.round()}';
  return '${r.width.round()}x${r.height.round()}'
      '${signed(r.left)}${signed(r.top)}';
}

/// The monitor that shows most of [region].
DisplayOutput? outputUnder(List<DisplayOutput> outputs, Rect region) {
  DisplayOutput? best;
  var most = 0.0;
  for (final output in outputs) {
    final part = output.logicalRect.intersect(region);
    if (part.width <= 0 || part.height <= 0) continue;
    if (part.width * part.height <= most) continue;
    most = part.width * part.height;
    best = output;
  }
  return best;
}

final recordingProvider = NotifierProvider<RecordingController, RecordingState>(
  RecordingController.new,
);

class RecordingController extends Notifier<RecordingState> {
  RecorderRun? _run;
  File? _file;

  /// Why it stops, if the user did not ask for it.
  CaptureProblem? _reason;
  final _watching = <Timer>[];
  Timer? _chipless;

  @override
  RecordingState build() {
    chipPresence.addListener(_followChip);
    ref
      ..listen(displayLayoutProvider, (_, _) => _followChip())
      ..onDispose(() {
        chipPresence.removeListener(_followChip);
        _rest();
        sidebar.held = false;
      });
    return const RecordingState();
  }

  ShellSettings get _settings => ref.read(shellSettingsProvider);
  CaptureController get _capture => ref.read(captureProvider.notifier);
  RecordingPace get _pace => ref.read(recordingPaceProvider);

  bool get _gone => !ref.mounted || state.cancelled;

  void _step(RecordingStep step) {
    // The panel must not come back into the first picture.
    sidebar.held =
        step == RecordingStep.preparing || step == RecordingStep.starting;
    state = state.copy(step: step);
  }

  /// The two sources to record, both null for none.
  Future<({String? system, String? microphone})> _audio() async {
    final system = recordSystem.read(_settings);
    final microphone = recordMicrophone.read(_settings);
    if (!system && !microphone) return (system: null, microphone: null);
    final sources = await ref.read(recorderProvider).sources();
    if (!ref.mounted) return (system: null, microphone: null);
    String find(bool system) {
      final source = chosenSource(
        _settings,
        sources ?? const [],
        system: system,
        outputs: ref.read(audioDevicesProvider),
        inputs: ref.read(microphonesProvider),
      );
      if (source == null) throw const CaptureException(CaptureProblem.source);
      return source.id;
    }

    return (
      system: system ? find(true) : null,
      microphone: microphone ? find(false) : null,
    );
  }

  /// Records the monitor of the settings, which is [monitor] unless one was
  /// chosen, or an area that the user drags on any of them.
  Future<void> start({
    required int? monitor,
    required RegionColors colors,
  }) async {
    final capture = ref.read(captureProvider);
    if (state.busy || capture.busy || capture.picking) return;
    final tools = ref.read(captureToolsProvider);
    final notices = ref.read(captureNoticesProvider);
    final hide = ref.read(panelHiderProvider);
    final clock = ref.read(captureClockProvider);
    final recorder = ref.read(recorderProvider);
    final control = _capture;
    void again() => unawaited(start(monitor: monitor, colors: colors));
    final area = control.areaOf(CaptureMode.record);

    _reason = null;
    control.forgetProblem();
    state = const RecordingState();
    _step(RecordingStep.preparing);
    var hidden = false;
    CaptureProblem? problem;
    String? detail;
    String? saved;
    // Until it has begun, whatever ends it leaves nothing behind.
    var begun = false;
    try {
      final programs = await control.programs();
      if (recordingUnavailable(programs, area) != null) {
        throw const CaptureException(CaptureProblem.recorderMissing);
      }
      if (_gone) return;
      final audio = await _audio();
      if (_gone) return;
      final wanted = recordingDisplay.read(_settings);
      final layout = ref.read(displayLayoutProvider);
      var output = recordableOutputs(layout)
          .where(
            (o) => wanted.isNotEmpty
                ? o.name == wanted
                : o.monitorId == (monitor ?? layout?.mainOutput?.monitorId),
          )
          .firstOrNull;
      if (area == CaptureArea.full && output == null) {
        throw const CaptureException(CaptureProblem.display);
      }
      final folder = await control.folder(CaptureMode.record);
      await discard(
        await reserveTemporary(
          folder,
          create: recordingFolder.read(_settings).isEmpty,
        ),
      );
      if (_gone) return;
      await notices.clear();
      hidden = true;
      if (!await hide()) {
        throw const CaptureException(CaptureProblem.recorderPanel);
      }
      if (_gone) return;

      Rect? global;
      if (area == CaptureArea.region) {
        _step(RecordingStep.selecting);
        final dragged = await tools.selectRegion(colors);
        if (dragged == null || _gone) return;
        _step(RecordingStep.preparing);
        // It could be opened again meanwhile.
        if (!await hide()) {
          throw const CaptureException(CaptureProblem.recorderPanel);
        }
        if (_gone) return;
        global = regionRect(dragged);
        final layout = ref.read(displayLayoutProvider);
        final region = global.shift(-(layout?.globalOrigin ?? Offset.zero));
        output = outputUnder(recordableOutputs(layout), region);
        if (output == null) {
          throw const CaptureException(CaptureProblem.display);
        }
        // The recorder takes the monitor under the middle of the area, and
        // nothing of any other. The areas may be rounded.
        final whole = output.logicalRect.inflate(1);
        if (region.expandToInclude(whole) != whole) {
          throw const CaptureException(CaptureProblem.oneDisplay);
        }
        state = state.copy(region: region);
      }

      // No recording without a way to stop it on the screen.
      state = state.copy(monitor: output!.monitorId);
      _step(RecordingStep.starting);
      if (!await _chipShown(output.monitorId)) {
        throw const CaptureException(CaptureProblem.recorderChip);
      }
      if (_gone) return;
      final file = await reserveRecording(
        folder,
        'Recording_${captureName(clock())}',
      );
      _file = file;
      if (_gone) return;
      final run = await recorder.start(
        RecordingPlan(
          monitor: global == null ? output.name : null,
          region: global == null ? null : recorderRegion(global),
          system: audio.system,
          microphone: audio.microphone,
          pointer: recordPointer.read(_settings),
          file: file.path,
        ),
      );
      _run = run;
      if (_gone) return;
      await _begun(run, file);
      if (_gone) return;
      begun = true;

      state = state.copy(started: clock());
      _step(RecordingStep.recording);
      unawaited(
        run.full.then((_) {
          if (_run == run) _stop(CaptureProblem.recordingFull);
        }),
      );
      _watchSources(run, recorder, audio.system, audio.microphone);
      _followChip();
      final end = await run.done;
      _run = null;
      _rest();
      if (!ref.mounted) return;
      if (state.step == RecordingStep.recording) {
        _reason = CaptureProblem.recorderEnded;
        _step(RecordingStep.saving);
      }
      (problem, detail, saved) = await _outcome(file, end);
    } on CaptureException catch (e) {
      problem = e.problem;
    } on Object {
      problem = CaptureProblem.recorderStart;
    } finally {
      // The recorder may take its time to go; the panel does not wait for it.
      if (ref.mounted) sidebar.held = false;
      if (_file case final file? when !begun) {
        if (_run case final run?) {
          run.stop();
          final slow = ref.mounted
              ? _later('Force stop ends it now. No file is kept.')
              : null;
          await run.done;
          slow?.cancel();
        }
        await discard(file);
      }
      _run = null;
      _file = null;
      if (ref.mounted) {
        final cancelled = state.cancelled;
        // What it says is over now.
        if (state.slow) unawaited(notices.clear());
        state = const RecordingState();
        sidebar.held = false;
        if (cancelled) problem = null;
      }
    }
    if (!ref.mounted) return;
    if (problem != null) {
      await control.report(
        CaptureMode.record,
        problem,
        hidden: hidden,
        detail: detail,
        again: again,
      );
    } else if (saved != null) {
      await control.tellSaved(
        'Recording saved',
        saved,
        const Duration(seconds: 5),
      );
    }
  }

  /// What became of a [file] whose recorder is gone.
  Future<(CaptureProblem?, String?, String?)> _outcome(
    File file,
    RecorderEnd end,
  ) async {
    final name = file.path.substring(file.path.lastIndexOf('/') + 1);
    // Its parts can be complete although the recorder was cut off, and it can
    // end well without having written the last part.
    final whole = end.code == 0 && await completeMp4(file);
    final empty = !whole && await sizeOf(file) == 0;
    if (empty) await discard(file);
    final reason = end.error.contains('No space left on device')
        ? CaptureProblem.recordingFull
        : _reason;
    if (reason == null && whole) return (null, null, file.path);
    final problem = reason ?? CaptureProblem.unfinished;
    final rest = empty
        ? 'No file was kept.'
        : whole && problem != CaptureProblem.recordingFull
        ? '$name was saved.'
        : '$name may be incomplete and may not open.';
    return (problem, '${problem.detail} $rest', null);
  }

  /// Comes back when the recorder really records: it runs and its file has
  /// something in it.
  Future<void> _begun(RecorderRun run, File file) async {
    final pace = _pace;
    RecorderEnd? end;
    unawaited(run.done.then((e) => end = e));
    final time = Stopwatch()..start();
    while (!_gone) {
      if (await sizeOf(file) > 0 && end == null) return;
      if (end case final end?) {
        throw CaptureException(startProblem(end));
      }
      if (time.elapsed > pace.start) {
        throw const CaptureException(CaptureProblem.recorderStart);
      }
      await Future<void>.delayed(pace.look);
    }
  }

  Future<bool> _chipShown(int monitor) async {
    if (chipPresence.on(monitor)) return true;
    final shown = Completer<bool>();
    void check() {
      if (!shown.isCompleted && chipPresence.on(monitor)) shown.complete(true);
    }

    chipPresence.addListener(check);
    final timer = Timer(_pace.chip, () {
      if (!shown.isCompleted) shown.complete(false);
    });
    try {
      return await shown.future;
    } finally {
      timer.cancel();
      chipPresence.removeListener(check);
    }
  }

  /// Keeps the chip on a monitor that is there, or else ends the recording.
  void _followChip() {
    if (!ref.mounted || state.step != RecordingStep.recording) return;
    final layout = ref.read(displayLayoutProvider);
    final outputs = recordableOutputs(layout);
    final there = outputs.any((o) => o.monitorId == state.monitor);
    if (there && chipPresence.on(state.monitor!)) {
      _chipless?.cancel();
      _chipless = null;
      return;
    }
    _chipless ??= Timer(_pace.chip, () => _stop(CaptureProblem.displayLost));
    if (there) return;
    final next =
        outputs
            .where((o) => o.monitorId == layout?.mainOutput?.monitorId)
            .firstOrNull ??
        outputs.firstOrNull;
    if (next != null) state = state.copy(monitor: next.monitorId);
  }

  void _watchSources(
    RecorderRun run,
    Recorder recorder,
    String? system,
    String? microphone,
  ) {
    if (system == null && microphone == null) return;
    var looking = false;
    _watching.add(
      Timer.periodic(_pace.sources, (_) async {
        if (looking) return;
        looking = true;
        try {
          final now = await recorder.sources();
          // Not hearing from the recorder does not mean that it is gone.
          // And its answer may come when another recording is running.
          if (now == null || !ref.mounted || _run != run) return;
          bool lost(String? id) => id != null && !now.any((s) => s.id == id);
          if (lost(microphone)) _stop(CaptureProblem.microphoneLost);
          if (lost(system)) _stop(CaptureProblem.systemLost);
        } finally {
          looking = false;
        }
      }),
    );
  }

  void _rest() {
    for (final timer in _watching) {
      timer.cancel();
    }
    _watching.clear();
    _chipless?.cancel();
    _chipless = null;
  }

  void _stop(CaptureProblem? reason) {
    if (!ref.mounted || state.step != RecordingStep.recording) return;
    _reason = reason;
    _rest();
    _step(RecordingStep.saving);
    _run?.stop();
    _watching.add(
      _later(
        'A long video can take a while to save. Force stop ends it now, but '
        'the file may be incomplete.',
      ),
    );
  }

  /// Says so if the recorder takes long to end, and offers [force]. The chip
  /// does that. Only without it, as when its monitor went, a notice does.
  Timer _later(String detail) {
    final notices = ref.read(captureNoticesProvider);
    final run = _run;
    bool over() => !ref.mounted || run == null || _run != run;
    return Timer(_pace.ending, () {
      if (over()) return;
      state = state.copy(slow: true);
      bool told() {
        if (state.monitor case final m? when chipPresence.on(m)) return false;
        unawaited(
          notices.show(
            title: 'Recording may still be running',
            detail: detail,
            length: const Duration(seconds: 30),
            action: 'Force stop',
            onAction: () {
              // It may be pressed late, when another recording runs.
              if (!over()) force();
            },
          ),
        );
        return true;
      }

      if (told()) return;
      _watching.add(
        Timer.periodic(_pace.chip, (timer) {
          if (over() || told()) timer.cancel();
        }),
      );
    });
  }

  /// Ends a recorder that does not end by itself. Only offered while
  /// [RecordingState.slow], and never done without the user.
  void force() {
    final run = _run;
    if (!ref.mounted ||
        !state.slow ||
        run == null ||
        state.stopControl == StopControl.forcing) {
      return;
    }
    state = state.copy(stopControl: StopControl.forcing);
    run.force();
    _watching.add(
      Timer(_pace.force, () {
        if (ref.mounted && _run == run) {
          state = state.copy(stopControl: StopControl.failed);
        }
      }),
    );
  }

  void keepWaiting() {
    if (state.slow && state.stopControl != StopControl.forcing) {
      state = state.copy(stopControl: StopControl.waiting);
    }
  }

  /// Finishes the file.
  void stop() => _stop(null);

  /// Before it has started. Nothing is kept.
  void cancel() {
    switch (state.step) {
      case RecordingStep.selecting:
        ref.read(captureToolsProvider).cancelSelection();
      case RecordingStep.preparing || RecordingStep.starting:
        state = state.copy(cancelled: true);
        sidebar.held = false;
        _run?.stop();
      case RecordingStep.idle ||
          RecordingStep.recording ||
          RecordingStep.saving:
    }
  }
}

/// Why the recorder ended without having recorded anything.
CaptureProblem startProblem(RecorderEnd end) {
  final error = end.error.toLowerCase();
  if (end.code == signalsCode) return CaptureProblem.recorderSignals;
  if (end.code == 127 || end.code == 126) return CaptureProblem.recorderMissing;
  if (error.contains('no space left')) return CaptureProblem.full;
  if (error.contains('not a valid audio device') ||
      error.contains('no default audio')) {
    return CaptureProblem.source;
  }
  if (error.contains('not found, expected one of')) {
    return CaptureProblem.display;
  }
  if (error.contains('permission') ||
      error.contains('not authorized') ||
      error.contains('canceled by the user')) {
    return CaptureProblem.recorderDenied;
  }
  return CaptureProblem.recorderStart;
}

/// The source that the settings mean, if it is there.
AudioSource? chosenSource(
  ShellSettings settings,
  List<AudioSource> sources, {
  required bool system,
  required AudioDevicesState outputs,
  required AudioInputState? inputs,
}) {
  final device = system
      ? outputs.activeDevice
      : inputs?.devices.where((d) => d.active).firstOrNull;
  return findSource(
    sources,
    system: system,
    chosen: (system ? recordSystemSource : recordMicrophoneSource).read(
      settings,
    ),
    name: device?.name,
    description: device?.description,
  );
}
