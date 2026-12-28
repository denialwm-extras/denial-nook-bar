// SPDX-License-Identifier: GPL-3.0-only
/// A recording from start to end without its buttons, with a recorder that
/// does what each test says.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/capture_tools.dart';
import 'package:licorice_nook_bar/options.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'panel_test.dart' as r;

const colors = RegionColors(
  cover: Color(0x8c000000),
  border: Color(0xffffb4a8),
);
const file = 'Recording_2030-01-02_03-04-05.mp4';

/// A layout that the test can change. Its origin is that of the second
/// monitor, left of the first.
class Screens extends DisplayLayoutController {
  static const _at = {1: 0.0, 2: -800.0};
  static DisplayLayout of(List<int> monitors) => DisplayLayout(
    epoch: 0,
    globalOrigin: const Offset(-800, 0),
    logicalSize: const Size(1800, 600),
    pixelSize: const Size(1800, 600),
    engineScale: 1,
    tickerMonitorId: monitors.firstOrNull ?? 0,
    systemBarMonitorId: monitors.firstOrNull ?? 0,
    systemBarSide: PanelEdge.top,
    systemBarThickness: 0,
    outputs: [
      for (final id in monitors)
        DisplayOutput(
          monitorId: id,
          name: 'out$id',
          logicalRect: Rect.fromLTWH(
            _at[id]! + 800,
            0,
            id == 1 ? 1000 : 800,
            600,
          ),
          pixelSize: Size(id == 1 ? 1000 : 800, 600),
          scale: 1,
          refreshRate: 60,
        ),
    ],
  );
  @override
  DisplayLayout? build() => of([1, 2]);
  void update(List<int> monitors) => state = of(monitors);
}

class Scene {
  Scene(this.world, {this.chips = true})
    : home = Directory.systemTemp.createTempSync('sidebar-recording') {
    c = r.container(
      capture: world,
      populated: true,
      screens: screens,
      paths: RuntimePaths(environment: {'HOME': home.path}),
      overrides: [
        captureClockProvider.overrideWithValue(
          () => DateTime(2030, 1, 2, 3, 4, 5),
        ),
        recordingPaceProvider.overrideWithValue(
          const RecordingPace(
            look: Duration(milliseconds: 1),
            start: Duration(milliseconds: 400),
            chip: Duration(milliseconds: 60),
            sources: Duration(milliseconds: 5),
            ending: Duration(milliseconds: 60),
            force: Duration(milliseconds: 40),
          ),
        ),
      ],
    );
    c.read(displayLayoutProvider);
    c.listen(recordingProvider, (_, now) {
      steps.add(now.step);
      // What the surface on each monitor does.
      scheduleMicrotask(
        () => chipPresence.set(this, chips ? now.monitor : null),
      );
    });
    addTearDown(() {
      c.dispose();
      chipPresence.set(this, null);
      sidebar
        ..held = false
        ..close();
      home.deleteSync(recursive: true);
    });
  }
  final CaptureWorld world;
  final Directory home;
  final screens = Screens();
  final steps = <RecordingStep>[];
  bool chips;
  late final ProviderContainer c;

  /// As when the monitor goes that it is on.
  void loseChip() {
    chips = false;
    chipPresence.set(this, null);
  }

  RecordingState get state => c.read(recordingProvider);
  RecordingController get control => c.read(recordingProvider.notifier);
  CaptureState get capture => c.read(captureProvider);
  void save(String id, Object value) =>
      c.read(shellSettingsProvider.notifier).setPluginOption(id, value);
  Future<void> start({int? monitor = 1}) =>
      control.start(monitor: monitor, colors: colors);

  /// Starts, and comes back once it records.
  Future<(Future<void>,)> recording({int? monitor = 1}) async {
    final whole = start(monitor: monitor);
    await reach(RecordingStep.recording);
    return (whole,);
  }

  Future<void> reach(RecordingStep step) => until(() => state.step == step);
  File at(String name) => File('${home.path}/Videos/Recordings/$name');
  List<String> get files {
    final folder = Directory('${home.path}/Videos/Recordings');
    if (!folder.existsSync()) return [];
    return [for (final f in folder.listSync()) f.path.split('/').last]..sort();
  }
}

Future<void> until(bool Function() done) async {
  final time = Stopwatch()..start();
  while (!done()) {
    if (time.elapsed > const Duration(seconds: 5)) fail('It took too long');
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  group('A recording', () {
    test('Starts after the panel left and is told when it is saved', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final held = <bool>[];
      world.begin = (run) {
        sidebar.open(1);
        held.add(sidebar.opened);
        run.file.writeAsBytesSync(mp4Start);
      };
      sidebar.open(1);
      final (whole,) = await s.recording();
      expect(world.calls, ['clear', 'hide', 'record out1']);
      expect(held, [false], reason: 'not in the first picture');
      expect((s.state.monitor, s.state.region), (1, null));
      expect(world.plans.single.file, s.at(file).path);
      expect(world.plans.single.pointer, true);
      expect(
        (world.plans.single.system, world.plans.single.microphone),
        (null, null),
      );
      expect(world.notices, isEmpty);
      // The sidebar has nothing to do with it any more.
      sidebar.open(1);
      expect(sidebar.opened, true);
      sidebar.close();
      await s.start();
      expect(world.runs.length, 1, reason: 'one at a time');

      s.control.stop();
      s.control.stop();
      await whole;
      expect(world.runs.single.stops, 1);
      expect(s.steps.toSet(), {
        RecordingStep.preparing,
        RecordingStep.starting,
        RecordingStep.recording,
        RecordingStep.saving,
        RecordingStep.idle,
      });
      final notice = world.notices.single;
      expect(
        (notice.title, notice.detail, notice.action, notice.length),
        ('Recording saved', file, 'Open folder', const Duration(seconds: 5)),
      );
      notice.onAction!();
      expect(world.calls.last, 'open ${s.home.path}/Videos/Recordings');
      expect(s.files, [file]);
      final (again,) = await s.recording();
      s.control.stop();
      await again;
      expect(s.files, ['Recording_2030-01-02_03-04-05-2.mp4', file]);
    });
    test('Is saved only once the recorder ended', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final (whole,) = await s.recording();
      final run = world.runs.single..onStop = () {};
      s.control.stop();
      await until(() => s.state.slow);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(world.notices, isEmpty, reason: 'the control says it');
      s.loseChip();
      await until(() => world.notices.isNotEmpty);
      final notice = world.notices.single;
      expect(
        (notice.title, notice.action),
        ('Recording may still be running', 'Force stop'),
      );
      expect(notice.detail, contains('may be incomplete'));
      expect((s.state.step, s.state.slow), (RecordingStep.saving, true));
      await s.start();
      expect(world.runs.length, 1);
      run.end(bytes: mp4Whole);
      await whole;
      expect(world.notices.last.title, 'Recording saved');
      expect(run.forces, 0, reason: 'only the user forces it');
      expect(s.state.slow, false);
      // The old button does nothing to the next recording.
      s.chips = true;
      final (next,) = await s.recording();
      s.control.stop();
      notice.onAction!();
      await next;
      expect(world.runs.last.forces, 0);
    });
    test('Force stop is offered late, and says what became of it', () async {
      for (final byNotice in [true, false]) {
        final world = CaptureWorld();
        final s = Scene(world);
        final (whole,) = await s.recording();
        final run = world.runs.single..onStop = () {};
        s.control
          ..force()
          ..stop()
          ..force();
        expect(run.forces, 0, reason: 'not before it was slow');
        if (byNotice) s.loseChip();
        await until(() => s.state.slow);
        if (byNotice) {
          await until(() => world.notices.isNotEmpty);
          world.notices.single.onAction!();
        } else {
          s.control.force();
        }
        await whole;
        expect((run.stops, run.forces), (1, 1));
        expect(world.notices.last.title, 'Could not finish recording');
        expect(world.notices.last.detail, contains('may be incomplete'));
        expect(s.files, [file], reason: 'what there is stays');
        expect(s.state.busy, false);
      }
    });
    test('The sidebar that was open does not come back by itself', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      sidebar.open(1);
      final (whole,) = await s.recording();
      expect(sidebar.held, false, reason: 'the user may open it');
      expect(sidebar.opened, false);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sidebar.opened, false);
      s.control.stop();
      await whole;
      expect(sidebar.opened, false);
    });
    test(
      'Force stop waits for exit and offers retry without claiming success',
      () async {
        final world = CaptureWorld();
        final s = Scene(world);
        final (whole,) = await s.recording();
        final run = world.runs.single
          ..onStop = () {}
          ..onForce = () {};
        s.control.stop();
        await until(() => s.state.slow);
        s.control.keepWaiting();
        expect(s.state.stopControl, StopControl.waiting);
        expect(run.forces, 0);
        s.control.force();
        expect(s.state.stopControl, StopControl.forcing);
        expect(s.state.busy, true);
        s.control.force();
        expect(run.forces, 1, reason: 'no duplicate signal while checking');
        await until(() => s.state.stopControl == StopControl.failed);
        expect(world.notices.any((n) => n.title == 'Recording saved'), false);
        expect(s.state.busy, true);
        s.control.force();
        expect(run.forces, 2);
        run.end(code: -9);
        await whole;
        expect(s.state.busy, false);
      },
    );
    test('That was not finished is not called saved', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      var (whole,) = await s.recording();
      world.runs.last.onStop = () => world.runs.last.end(code: 1);
      s.control.stop();
      await whole;
      expect(world.notices.single.title, 'Could not finish recording');
      expect(
        world.notices.single.detail,
        'The file was not completed. $file may be incomplete and may not open.',
      );
      expect(s.files, [file], reason: 'the user may still use it');
      s.at(file).deleteSync();
      (whole,) = await s.recording();
      world.runs.last.onStop = () => world.runs.last.end(bytes: []);
      s.control.stop();
      await whole;
      expect(
        world.notices.last.detail,
        'The file was not completed. No file was kept.',
      );
      expect(s.files, isEmpty);
    });
    test('That ends by itself says so', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final (whole,) = await s.recording();
      world.runs.single.end(code: 1, bytes: mp4Whole);
      await whole;
      expect(world.notices.single.title, 'Recording stopped');
      expect(
        world.notices.single.detail,
        'The recorder ended by itself. '
        '$file may be incomplete and may not open.',
      );
    });
    test('That was cut off is not called saved, however it looks', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      for (final (code, error, title) in [
        (137, '', 'Could not finish recording'),
        (1, '', 'Could not finish recording'),
        (0, 'av_write: No space left on device', 'Storage is full'),
      ]) {
        final (whole,) = await s.recording();
        final run = world.runs.last;
        run.onStop = () => run.end(code: code, error: error, bytes: mp4Whole);
        s.control.stop();
        await whole;
        final notice = world.notices.last;
        expect(notice.title, title);
        expect(
          notice.detail,
          endsWith(' $file may be incomplete and may not open.'),
        );
        expect(s.files, [file], reason: 'the user may still use it');
        s.at(file).deleteSync();
      }
    });
    test('Stops when the disk is full', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final (whole,) = await s.recording();
      world.runs.single
        ..onStop = (() =>
            world.runs.single.end(code: 1, error: 'No space left on device'))
        ..fill();
      await whole;
      final notice = world.notices.single;
      expect(
        (notice.title, notice.action),
        ('Storage is full', 'Choose folder'),
      );
      expect(
        notice.detail,
        'Recording stopped. Choose another folder. '
        '$file may be incomplete and may not open.',
      );
      expect(world.runs.single.stops, 1);
      notice.onAction!();
      expect((sidebar.opened, sidebar.atCapture), (true, true));
      expect(s.capture.about, CaptureMode.record);
    });
    test('Is kept when the plugin goes away', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final (whole,) = await s.recording();
      s.c.dispose();
      // The real recorder is told by its own end of the pipe.
      world.runs.single.end(bytes: mp4Whole);
      await whole;
      expect(s.files, [file]);
      expect(world.notices, isEmpty);
    });
  });

  group('Before it starts', () {
    test('A cancel leaves nothing, wherever it comes', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      final leaving = Completer<bool>();
      world.leaves = () => leaving.future;
      var whole = s.start();
      await until(() => world.calls.contains('hide'));
      s.control.cancel();
      expect(sidebar.held, false);
      leaving.complete(true);
      await whole;
      expect(world.runs, isEmpty);

      world
        ..leaves = null
        ..begin = (_) {};
      whole = s.start();
      await until(() => world.runs.isNotEmpty);
      s.control.cancel();
      await whole;
      expect(world.runs.single.stops, greaterThan(0));
      expect(s.files, isEmpty);
      expect(world.notices, isEmpty);
      expect(s.capture.problem, null);
      expect(s.state.busy, false);
    });
    test('A recorder that will not go is not forced, nor in the way', () async {
      final world = CaptureWorld()..begin = (run) => run.onStop = () {};
      final s = Scene(world);
      final whole = s.start();
      await until(() => world.runs.isNotEmpty);
      await until(() => world.runs.single.stops > 0);
      expect(s.state.busy, true, reason: 'no second one beside it');
      sidebar.open(1);
      expect(sidebar.opened, true);
      await until(() => s.state.slow);
      expect(world.notices, isEmpty, reason: 'the control says it');
      s.loseChip();
      await until(() => world.notices.isNotEmpty);
      expect(world.notices.single.title, 'Recording may still be running');
      expect(world.notices.single.action, 'Force stop');
      world.notices.clear();
      world.runs.single.end(code: 1);
      await whole;
      expect(s.files, isEmpty);
      expect(world.notices.single.title, 'Could not start recording');
    });
    test('A plugin that goes away leaves nothing', () async {
      final world = CaptureWorld()..begin = (_) {};
      final s = Scene(world);
      final whole = s.start();
      await until(() => world.runs.isNotEmpty);
      s.c.dispose();
      await whole;
      expect(s.files, isEmpty);
      expect(world.notices, isEmpty);
      expect(sidebar.held, false);
    });
    test('There is no recording without Stop on the screen', () async {
      final world = CaptureWorld();
      final s = Scene(world, chips: false);
      await s.start();
      expect(world.runs, isEmpty);
      expect(world.notices.single.title, 'Could not start recording');
      expect(
        world.notices.single.detail,
        'The Stop control could not be shown.',
      );
      s.chips = true;
      world.notices.single.onAction!();
      await s.reach(RecordingStep.recording);
      s.control.stop();
      await s.reach(RecordingStep.idle);
      expect(s.files, [file]);
    });
    test('Each failure of the recorder is told', () async {
      final world = CaptureWorld();
      final s = Scene(world);
      for (final (code, error, title, action) in [
        (1, 'gsr error: whatever', 'Could not start recording', 'Try again'),
        (127, '', 'Screen recording unavailable', null),
        (
          60,
          'permission to record was denied',
          'Screen permission denied',
          'Try again',
        ),
        (
          1,
          "Audio device 'x' is not a valid audio device",
          'Audio source unavailable',
          'Choose source',
        ),
        (1, 'No space left on device', 'Storage is full', 'Choose folder'),
      ]) {
        world.begin = (run) => run.end(code: code, error: error);
        await s.start();
        final notice = world.notices.last;
        expect((notice.title, notice.action), (title, action), reason: error);
        expect(s.files, isEmpty);
        expect(s.state.busy, false);
      }
    });
    test('The panel that does not leave is not recorded', () async {
      final world = CaptureWorld()..leaves = () async => false;
      final s = Scene(world);
      await s.start();
      expect(world.runs, isEmpty);
      expect(
        world.notices.single.detail,
        'The sidebar did not leave the screen.',
      );
    });
    test('What is missing is said while the panel is open', () async {
      final world = CaptureWorld()..recorder = false;
      final s = Scene(world);
      sidebar.open(1);
      await s.start();
      expect(s.capture.problem, CaptureProblem.recorderMissing);
      world.recorder = true;
      s.c.invalidate(captureProgramsProvider);
      s.save(recordingFolder.id, '${s.home.path}/gone');
      await s.start();
      expect(s.capture.problem, CaptureProblem.folder);
      s.save(recordingFolder.id, '');
      s.save(recordingDisplay.id, 'out9');
      await s.start();
      expect(s.capture.problem, CaptureProblem.display);
      expect(world.calls, isEmpty);
      expect(world.notices, isEmpty);
      expect((sidebar.opened, s.capture.about), (true, CaptureMode.record));
    });
  });

  group('Where', () {
    test('The chosen monitor goes before that of the panel', () async {
      final world = CaptureWorld();
      final s = Scene(world)..save(recordingDisplay.id, 'out2');
      s.save(recordPointer.id, false);
      final (whole,) = await s.recording();
      expect(world.plans.single.monitor, 'out2');
      expect(world.plans.single.pointer, false);
      expect(s.state.monitor, 2);
      s.control.stop();
      await whole;
    });
    test('A region can be on any monitor, and the chip goes there', () async {
      final world = CaptureWorld()..area = '-700,20 700x300';
      final s = Scene(world);
      s.c.read(captureProvider.notifier).choose(CaptureArea.region);
      final (whole,) = await s.recording();
      expect(world.calls, [
        'clear',
        'hide',
        'select',
        'hide',
        'record 700x300-700+20',
      ]);
      expect(s.state.monitor, 2);
      expect(s.state.region, const Rect.fromLTWH(100, 20, 700, 300));
      s.control.stop();
      await whole;
    });
    test('A region across two monitors is not recorded in part', () async {
      final world = CaptureWorld()..area = '-500,20 700x300';
      final s = Scene(world);
      s.c.read(captureProvider.notifier).choose(CaptureArea.region);
      await s.start();
      expect(world.runs, isEmpty);
      expect(s.files, isEmpty);
      final notice = world.notices.single;
      expect(
        (notice.title, notice.detail, notice.action),
        (
          'Could not record region',
          'Select an area on a single display.',
          'Try again',
        ),
      );
      // Up to the edge is still on it, also where a scale makes it rounded.
      world.area = '-801,0 802x600';
      notice.onAction!();
      await s.reach(RecordingStep.recording);
      expect(s.state.monitor, 2);
      s.control.stop();
      await s.reach(RecordingStep.idle);
    });
    test('A region that is not chosen records nothing', () async {
      final world = CaptureWorld()..selection = Completer();
      final s = Scene(world)..save(recordingArea.id, CaptureArea.region.name);
      final whole = s.start();
      await s.reach(RecordingStep.selecting);
      expect(sidebar.held, false);
      s.control.cancel();
      await whole;
      expect(world.calls.last, 'cancel selection');
      expect(world.runs, isEmpty);
      expect(world.notices, isEmpty);
      expect(s.files, isEmpty);
    });
    test(
      'The chip moves when its monitor goes, and Stop still works',
      () async {
        final world = CaptureWorld();
        final s = Scene(world);
        final (whole,) = await s.recording();
        s.screens.update([2]);
        expect(s.state.monitor, 2);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(s.state.step, RecordingStep.recording);
        s.control.stop();
        await whole;
        expect(world.notices.single.title, 'Recording saved');
      },
    );
    test('Without a monitor for Stop it ends and is saved', () async {
      final world = CaptureWorld();
      for (final lost in [
        (Scene s) => s.screens.update([]),
        (Scene s) => s.loseChip(),
      ]) {
        final s = Scene(world);
        final (whole,) = await s.recording();
        lost(s);
        await whole;
        expect(world.runs.last.stops, 1);
        expect(world.notices.last.title, 'Recording stopped');
        expect(
          world.notices.last.detail,
          'No display was left for the Stop control. $file was saved.',
        );
        expect(s.files, [file]);
      }
    });
  });

  group('Sound', () {
    test('Comes from the default output, or the source chosen', () async {
      final world = CaptureWorld();
      final s = Scene(world)..save(recordSystem.id, true);
      var (whole,) = await s.recording();
      expect(world.plans.last.system, 'test.speakers.monitor');
      s.control.stop();
      await whole;
      s
        ..save(recordSystem.id, false)
        ..save(recordMicrophone.id, true)
        ..save(recordMicrophoneSource.id, 'test.headset');
      (whole,) = await s.recording();
      expect(
        (world.plans.last.system, world.plans.last.microphone),
        (null, 'test.headset'),
      );
      s.control.stop();
      await whole;
    });
    test('That is not there blocks, before anything happens', () async {
      final world = CaptureWorld();
      final s = Scene(world)
        ..save(recordSystem.id, true)
        ..save(recordSystemSource.id, 'gone.monitor');
      await s.start();
      expect(s.capture.problem, CaptureProblem.source);
      s.save(recordSystemSource.id, '');
      world.audio = null;
      await s.start();
      expect(s.capture.problem, CaptureProblem.source);
      expect(world.calls, isEmpty);
    });
    test('Of both is recorded, in one track', () async {
      final world = CaptureWorld();
      final s = Scene(world)
        ..save(recordSystem.id, true)
        ..save(recordMicrophone.id, true)
        ..save(recordMicrophoneSource.id, 'test.microphone');
      final (whole,) = await s.recording();
      final arguments = world.plans.single.arguments;
      expect(
        arguments,
        containsAllInOrder([
          '-a',
          'device:test.speakers.monitor|device:test.microphone',
        ]),
      );
      expect(arguments.where((a) => a == '-a').length, 1);
      s.control.stop();
      await whole;
      expect(world.notices.single.title, 'Recording saved');
    });
    test('Of both needs both, before and during a recording', () async {
      for (final (source, id, problem) in [
        (recordMicrophoneSource, 'test.headset', CaptureProblem.microphoneLost),
        (recordSystemSource, 'test.screen.monitor', CaptureProblem.systemLost),
      ]) {
        final world = CaptureWorld();
        final s = Scene(world)
          ..save(recordSystem.id, true)
          ..save(recordMicrophone.id, true)
          ..save(recordMicrophoneSource.id, 'test.microphone')
          ..save(source.id, 'gone');
        await s.start();
        expect(s.capture.problem, CaptureProblem.source);
        expect(world.runs, isEmpty, reason: 'not with only one of them');
        s.save(source.id, id);
        final (whole,) = await s.recording();
        world.audio = [
          for (final a in world.audio!)
            if (a.id != id) a,
        ];
        await whole;
        expect(world.runs.single.stops, 1);
        expect(s.capture.problem, problem);
        expect(s.files, [file]);
      }
    });
    test('Is not recorded with both off', () async {
      final world = CaptureWorld();
      final s = Scene(world)..save(recordMicrophoneSource.id, 'test.headset');
      final (whole,) = await s.recording();
      expect(world.plans.single.arguments, isNot(contains('-a')));
      s.control.stop();
      await whole;
    });
    test('That is unplugged ends it, and nothing else is taken', () async {
      for (final (on, source, id, title) in [
        (
          recordMicrophone,
          recordMicrophoneSource,
          'test.headset',
          'Microphone disconnected',
        ),
        (
          recordSystem,
          recordSystemSource,
          'test.screen.monitor',
          'System audio source disconnected',
        ),
      ]) {
        final world = CaptureWorld();
        final s = Scene(world)
          ..save(on.id, true)
          ..save(source.id, id);
        final (whole,) = await s.recording();
        final all = world.audio!;
        world.audio = null;
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(s.state.step, RecordingStep.recording, reason: 'no answer');
        world.audio = [
          for (final a in all)
            if (a.id != id) a,
        ];
        await whole;
        expect(world.runs.single.stops, 1);
        final notice = world.notices.single;
        expect((notice.title, notice.action), (title, 'Choose source'));
        expect(
          notice.detail,
          'Recording stopped. Choose a source before restarting. '
          '$file was saved.',
        );
        world.audio = all;
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(world.runs.length, 1, reason: 'it does not start again');
      }
    });
  });

  test('What the recorder says before it ends', () {
    expect(
      startProblem((
        code: 1,
        error: 'display "x" not found, expected one of: ...',
      )),
      CaptureProblem.display,
    );
    expect(
      startProblem((code: 60, error: 'desktop portal: canceled by the user')),
      CaptureProblem.recorderDenied,
    );
  });
}
