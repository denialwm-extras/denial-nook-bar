// SPDX-License-Identifier: GPL-3.0-only
/// The recorder as a program. Scripts of these tests stand in for it, so
/// neither the screen nor any sound is ever recorded.
library;

import 'dart:async';
import 'dart:io';

import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/recorder.dart';
import 'package:licorice_nook_bar/recording_controller.dart' show startProblem;
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

late Directory home;
File at(String name) => File('${home.path}/$name');

/// Starts its file, and finishes it when it gets SIGINT. It talks before that,
/// like the real one.
const recording = r'''
cp "$here/start" "$file"
trap 'echo stopping; echo stopping >&2; cp "$here/whole" "$file"; exit 0' INT
echo $$ > "$here/pid"
while :; do sleep 0.02; done''';

String program(String body) {
  final file = at('recorder');
  file.writeAsStringSync(
    '#!/bin/sh\n'
    'here="${home.path}"\n'
    'printf "%s\\n" "\$@" > "\$here/given"\n'
    'echo "\$WAYLAND_DISPLAY" > "\$here/display"\n'
    'for file; do :; done\n'
    '$body\n',
  );
  Process.runSync('/bin/chmod', ['+x', file.path]);
  return file.path;
}

SystemRecorder recorder(
  String body, {
  String shell = '/bin/sh',
  String env = '/usr/bin/env',
}) {
  final made = SystemRecorder(
    const {'WAYLAND_DISPLAY': 'wayland-test'},
    program: program(body),
    proc: '/nonexistent',
    shell: shell,
    env: env,
  );
  addTearDown(made.dispose);
  return made;
}

RecordingPlan plan({String? system, String? microphone}) => RecordingPlan(
  monitor: 'DP-1',
  system: system,
  microphone: microphone,
  pointer: true,
  file: at('video.mp4').path,
);

Future<void> until(bool Function() done) async {
  final time = Stopwatch()..start();
  while (!done()) {
    if (time.elapsed > const Duration(seconds: 8)) fail('It took too long');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// What a program that Denial starts inherits: these signals held back, and
/// SIGINT ignored as well.
const held = ['--block-signal=INT,TERM,USR1,USR2,TTOU', '--ignore-signal=INT'];

/// A shell that starts like that. It says so first, so that a test cannot pass
/// without it.
String heldShell() {
  final file = at('held');
  file.writeAsStringSync(
    '#!/bin/sh\n'
    'exec /usr/bin/env ${held.join(' ')} /bin/sh -c '
    "'grep -E \"Sig(Blk|Ign)\" /proc/self/status > \"\$0\"; "
    "exec /bin/sh \"\$@\"' '${home.path}/signals' \"\$@\"\n",
  );
  Process.runSync('/bin/chmod', ['+x', file.path]);
  return file.path;
}

void expectHeld() {
  final masks = [
    for (final line in at('signals').readAsLinesSync())
      int.parse(line.split('\t').last, radix: 16),
  ];
  expect(masks.first & 0x204a02, 0x204a02, reason: 'held back');
  expect(masks.last & 0x2, 0x2, reason: 'ignored');
}

/// Every process of this test that is still there, the waiting one too.
List<String> processes() => [
  for (final entry in Directory('/proc').listSync())
    if (int.tryParse(entry.path.substring(6)) != null)
      if (commandOf(entry.path) case final command
          when command.contains(home.path))
        command,
];
String commandOf(String process) {
  try {
    return File('$process/cmdline').readAsStringSync();
  } on Object {
    return '';
  }
}

Future<void> begun() =>
    until(() => at('pid').existsSync() && at('pid').lengthSync() > 0);

Future<void> savedAndAlone() async {
  await until(() => processes().isEmpty);
  expect(await completeMp4(at('video.mp4')), true);
}

void main() {
  setUp(() {
    home = Directory.systemTemp.createTempSync('sidebar-recorder');
    at('start').writeAsBytesSync(mp4Start);
    at('whole').writeAsBytesSync(mp4Whole);
  });
  tearDown(() => home.deleteSync(recursive: true));

  group('A recording is saved and leaves no process behind', () {
    test('When it is told to stop', () async {
      final run = await recorder(recording).start(plan());
      await begun();
      expect(await completeMp4(at('video.mp4')), false);
      expect(processes(), isNotEmpty);
      run.stop();
      final end = await run.done;
      expect(end.code, 0);
      expect(end.error, contains('stopping'));
      await savedAndAlone();
    });
    test('When only its input is closed', () async {
      final made = recorder(recording);
      final run = await made.start(plan());
      await begun();
      // A program started later must not hold the pipe open.
      final other = await Process.start('/bin/sleep', ['30']);
      addTearDown(other.kill);
      made.dispose();
      expect((await run.done).code, 0);
      await savedAndAlone();
    });
    test('When the shell is killed', () async {
      // A shell in the place of Denial: it holds the other end of the pipe.
      final parent = await Process.start('/bin/bash', [
        '-c',
        r'''
exec 9> >(exec /bin/sh "$@")
echo ready
read -r _''',
        'parent',
        ...recorderArguments(program(recording), plan().arguments),
      ]);
      await begun();
      parent.kill(ProcessSignal.sigkill);
      await parent.exitCode;
      unawaited(parent.stdout.drain<void>());
      unawaited(parent.stderr.drain<void>());
      await savedAndAlone();
    });
    test('When nobody reads what it says any more', () async {
      // The reading ends close with the shell too.
      final parent = await Process.start('/bin/bash', [
        '-c',
        r'''
exec 9> >(exec /bin/sh "$@" > >(exec true) 2>&1)
read -r _''',
        'parent',
        ...recorderArguments(program(recording), plan().arguments),
      ]);
      await begun();
      parent.kill(ProcessSignal.sigkill);
      await parent.exitCode;
      await savedAndAlone();
    });
  });

  group('Started by Denial, which holds signals back', () {
    test('Stop is heard and the file is finished', () async {
      final run = await recorder(recording, shell: heldShell()).start(plan());
      await begun();
      expectHeld();
      run.stop();
      expect((await run.done.timeout(const Duration(seconds: 5))).code, 0);
      await savedAndAlone();
    });
    test('So is the end of the shell', () async {
      final parent = await Process.start('/bin/bash', [
        '-c',
        r'''
exec 9> >(exec "$@")
read -r _''',
        'parent',
        heldShell(),
        ...recorderArguments(program(recording), plan().arguments),
      ]);
      await begun();
      expectHeld();
      parent.kill(ProcessSignal.sigkill);
      await parent.exitCode;
      await savedAndAlone();
    });
    test('Force stop ends one that does not listen', () async {
      final run = await recorder(
        'cp "\$here/start" "\$file"; trap "" INT TERM; echo \$\$ > "\$here/pid"\n'
        'while :; do sleep 0.02; done',
        shell: heldShell(),
      ).start(plan());
      await begun();
      var gone = false;
      unawaited(run.done.whenComplete(() => gone = true));
      run.stop();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(gone, false, reason: 'it is never forced by itself');
      run.force();
      expect((await run.done).code, -9);
      await until(() => processes().isEmpty);
      expect(await completeMp4(at('video.mp4')), false);
    });
    test('Without a working env nothing starts', () async {
      File tool(String name, String body) {
        final file = at(name)..writeAsStringSync('#!/bin/sh\n$body\n');
        Process.runSync('/bin/chmod', ['+x', file.path]);
        return file;
      }

      for (final env in [
        '/nonexistent/env',
        // Does not know the option, as in busybox.
        tool('refuses', 'exit 125').path,
        // Knows it, and still leaves the signals as they were.
        tool('ignores', r'shift; exec "$@"').path,
        // INT alone is insufficient for session loss and cancellation.
        tool(
          'partial',
          r'shift; exec /usr/bin/env --default-signal=INT "$@"',
        ).path,
      ]) {
        final run = await recorder(
          recording,
          shell: heldShell(),
          env: env,
        ).start(plan());
        final end = await run.done.timeout(const Duration(seconds: 5));
        expect(end.code, signalsCode, reason: env);
        expect(startProblem(end), CaptureProblem.recorderSignals);
        expect(at('pid').existsSync(), false, reason: env);
        expect(at('video.mp4').existsSync(), false, reason: env);
        await until(() => processes().isEmpty);
      }
    });
  });

  test('Its own failure keeps its code and its words', () async {
    final run = await recorder('echo "gsr error: something" >&2; exit 7')
        .start(plan());
    expect(await run.done, (code: 7, error: 'gsr error: something\n'));
    await until(() => processes().isEmpty);
    final gone = SystemRecorder(
      const {'WAYLAND_DISPLAY': 'wayland-test'},
      program: '/nonexistent/recorder',
      proc: '/nonexistent',
    );
    expect((await (await gone.start(plan())).done).code, 127);
  });

  test('A full disk is noticed while it still runs', () async {
    final run = await recorder(
      recording.replaceFirst(
        'echo \$\$',
        'echo "av_write_frame: No space left on device" >&2; echo \$\$',
      ),
    ).start(plan());
    await run.full.timeout(const Duration(seconds: 5));
    run.stop();
    await run.done;
  });

  test('Much output does not stop it', () async {
    final run = await recorder(
      'i=0; while [ \$i -lt 20000 ]; do '
      'echo "a line of output"; echo "a line of errors" >&2; i=\$((i+1)); done',
    ).start(plan());
    final end = await run.done.timeout(const Duration(seconds: 20));
    expect(end.code, 0);
    expect(end.error.length, lessThanOrEqualTo(8192));
  });

  test('Arguments go to it as they are', () async {
    final odd = RecordingPlan(
      monitor: r'DP 1; $(touch x) "',
      system: 'out.monitor',
      microphone: 'mic|1',
      pointer: false,
      file: "${home.path}/it's.mp4",
    );
    await (await recorder('exit 0').start(odd)).done;
    expect(at('given').readAsLinesSync(), odd.arguments);
    expect(at('display').readAsStringSync(), 'wayland-test\n');
    expect(odd.arguments, [
      '-w', r'DP 1; $(touch x) "', '-c', 'mp4', '-f', '60', //
      '-cursor', 'no', '-a', 'device:out.monitor|device:mic|1',
      '-exclude-metadata', 'yes', '-v', 'no', '-o', "${home.path}/it's.mp4",
    ]);
    expect(
      const RecordingPlan(
        region: '300x200-10+20',
        pointer: true,
        file: '/f',
      ).arguments,
      [
        '-w', 'region', '-region', '300x200-10+20', '-c', 'mp4', '-f', '60', //
        '-cursor', 'yes', '-exclude-metadata', 'yes', '-v', 'no', '-o', '/f',
      ],
    );
  });

  group('Audio sources', () {
    const listed =
        'default_output|Default output\n'
        'default_input|Default input\n'
        'card.a.monitor|Monitor of Speakers\n'
        'card.b.monitor|Monitor of Screen\n'
        'card.a|Microphone | front\n'
        'nonsense\n';
    test('Are read without the ones that may change', () async {
      final sources = (await recorder("cat <<'LIST'\n${listed}LIST")
          .sources())!;
      expect(at('given').readAsLinesSync(), ['--list-audio-devices']);
      expect(sources.map((s) => (s.id, s.name, s.system)), [
        ('card.a.monitor', 'Speakers', true),
        ('card.b.monitor', 'Screen', true),
        ('card.a', 'Microphone | front', false),
      ]);
      expect(await recorder('exit 1').sources(), null);
    });
    test('One is never taken in place of another', () {
      final sources = readAudioSources(listed);
      String? find(
        bool system, {
        String chosen = '',
        String? name,
        String? description,
      }) => findSource(
        sources,
        system: system,
        chosen: chosen,
        name: name,
        description: description,
      )?.id;
      expect(find(true, chosen: 'card.b.monitor'), 'card.b.monitor');
      expect(find(true, chosen: 'gone.monitor', name: 'card.a'), null);
      expect(find(true, chosen: 'card.a'), null, reason: 'a microphone');
      expect(find(true, name: 'card.a'), 'card.a.monitor');
      expect(find(false, name: 'card.a'), 'card.a');
      expect(
        find(true, name: 'other', description: 'Screen'),
        'card.b.monitor',
      );
      expect(find(true, name: 'other', description: 'None'), null);
      expect(find(true), null);
    });
    test('Together go into one track', () {
      List<String> sound({String? system, String? microphone}) {
        final all = plan(system: system, microphone: microphone).arguments;
        return [
          for (final (i, a) in all.indexed)
            if (a == '-a') all[i + 1],
        ];
      }

      expect(sound(system: 'a.monitor', microphone: 'b'), [
        'device:a.monitor|device:b',
      ]);
      expect(sound(system: 'a.monitor'), ['device:a.monitor']);
      expect(sound(microphone: 'b'), ['device:b']);
      expect(sound(), isEmpty);
    });
  });

  test('Only a finished MP4 counts as saved', () async {
    Future<bool> whole(List<int> bytes) =>
        completeMp4(at('test.mp4')..writeAsBytesSync(bytes));
    expect(await whole(mp4Whole), true);
    expect(await whole([]), false);
    expect(await whole(mp4Start), false);
    expect(await whole(mp4Whole.sublist(0, mp4Whole.length - 1)), false);
    expect(await whole([...mp4Whole, 0]), false);
    expect(
      await whole([
        ...mp4Part('ftyp', [1]),
        ...mp4Part('mdat', [1]),
      ]),
      false,
      reason: 'no index',
    );
    expect(await whole(List.filled(64, 0)), false);
    // The long form of a length.
    expect(
      await whole([
        ...mp4Part('ftyp', [1]),
        ...[0, 0, 0, 1, ...'mdat'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 18, 9, 9],
        ...mp4Part('moov', [1]),
      ]),
      true,
    );
    expect(await completeMp4(at('nothing.mp4')), false);
  });
}
