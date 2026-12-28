// SPDX-License-Identifier: GPL-3.0-only
/// The chip with Stop, the recording button and the Recording tab. Nothing is
/// recorded.
library;

import 'dart:async';
import 'dart:io';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/surface_hosting.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:licorice_nook_bar/capture_control.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/capture_screen.dart';
import 'package:licorice_nook_bar/capture_tools.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/panel_area.dart';
import 'package:licorice_nook_bar/panel_presence.dart';
import 'package:licorice_nook_bar/recording_chip.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'first_page_test.dart' show load, save, saved, show, writePicture;
import 'page_test.dart' show open, tap;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

final noon = DateTime(2030, 1, 1, 12);

/// Is in the state that a test puts it in.
class FixedRecording extends RecordingController {
  FixedRecording([this.first = const RecordingState()]);
  final RecordingState first;
  final calls = <String>[];
  @override
  RecordingState build() => first;
  void put(RecordingState now) => state = now;
  @override
  Future<void> start({
    required int? monitor,
    required RegionColors colors,
  }) async => calls.add('start $monitor');
  @override
  void stop() => calls.add('stop');
  @override
  void cancel() => calls.add('cancel');
  @override
  void force() => calls.add('force');
}

RecordingState at(RecordingStep step, {Rect? region, bool cancelled = false}) =>
    RecordingState(
      step: step,
      monitor: 1,
      region: region,
      started: step == RecordingStep.recording || step == RecordingStep.saving
          ? noon
          : null,
      cancelled: cancelled,
    );

final chipFinder = find.byType(RecordingChip);
Finder row(String start) =>
    find.byWidgetPredicate((w) => w is Pressable && w.label.startsWith(start));
Finder inChip(String label) =>
    find.descendant(of: chipFinder, matching: base.pressable(label));

Future<ProviderContainer> tab(
  WidgetTester t, {
  CaptureWorld? world,
  FixedRecording? recording,
  Size size = const Size(520, 960),
}) async {
  final c = await show(
    t,
    size: size,
    capture: world,
    populated: true,
    overrides: [
      recordingProvider.overrideWith(() => recording ?? FixedRecording()),
    ],
  );
  await open(t);
  await tap(t, 'Capture settings');
  await tap(t, 'Recording');
  await load(t);
  return c;
}

void main() {
  setUpAll(base.loadReviewFonts);
  tearDown(() {
    sidebar
      ..held = false
      ..close();
  });

  group('The chip', () {
    testWidgets('Is below the bar, beside the sidebar, and stops', (t) async {
      final recording = FixedRecording();
      var now = noon;
      final c = await show(
        t,
        size: const Size(1280, 720),
        bar: 40,
        dpr: 1,
        chip: true,
        clock: () => now,
        overrides: [
          recordingProvider.overrideWith(() => recording),
          captureClockProvider.overrideWithValue(() => now),
        ],
      );
      expect(chipFinder, findsNothing);
      expect(chipPresence.on(1), false);
      recording.put(at(RecordingStep.recording));
      await t.pump();
      expect(chipPresence.on(1), true);
      expect(t.getRect(chipFinder), const Rect.fromLTWH(490, 45, 300, 48));
      expect(t.getSize(inChip('Stop')), const Size(114, 40));
      expect(
        c.read(shellInteractionRegistryProvider).childRegionsAboveWindows,
        isNotEmpty,
      );
      expect(find.text('00:00'), findsOneWidget);
      // Nothing moves between two seconds.
      await r.settle(t);
      expect(t.binding.hasScheduledFrame, false);
      now = noon.add(const Duration(minutes: 61, seconds: 5));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('1:01:05'), findsOneWidget);
      await open(t);
      expect(
        t.getRect(chipFinder).overlaps(t.getRect(find.byType(SidebarPanel))),
        false,
      );
      sidebar.close();
      await r.settle(t);
      expect(chipFinder, findsOneWidget);
      expect(recording.calls, isEmpty);
      await t.tap(inChip('Stop'));
      expect(recording.calls, ['stop']);

      recording.put(at(RecordingStep.saving));
      await t.pump();
      expect(find.text('Saving recording…'), findsOneWidget);
      expect(
        find.descendant(of: chipFinder, matching: find.byType(Pressable)),
        findsNothing,
      );
      recording.put(const RecordingState());
      await t.pump();
      expect(chipFinder, findsNothing);
      expect(chipPresence.on(1), false);
      expect(
        c.read(shellInteractionRegistryProvider).childRegionsAboveWindows,
        isEmpty,
      );
    });
    testWidgets('Can cancel before the start, once', (t) async {
      final recording = FixedRecording(at(RecordingStep.starting));
      await show(
        t,
        size: const Size(800, 600),
        chip: true,
        overrides: [recordingProvider.overrideWith(() => recording)],
      );
      await t.tap(inChip('Cancel'));
      expect(recording.calls, ['cancel']);
      recording.put(at(RecordingStep.starting, cancelled: true));
      await t.pump();
      expect(t.widget<Pressable>(inChip('Cancel')).onTap, null);
    });
    testWidgets('Is only on its own monitor and never when locked', (t) async {
      final recording = FixedRecording(
        const RecordingState(step: RecordingStep.recording, monitor: 2),
      );
      await show(
        t,
        chip: true,
        overrides: [recordingProvider.overrideWith(() => recording)],
      );
      expect(chipFinder, findsNothing);
      const surface = RecordingSurface();
      final displays = r.screenLayout(const Size(800, 600));
      expect(surface.place(r.screenEnvironment(displays))!.visible, true);
      expect(
        surface.place(r.screenEnvironment(displays, locked: true))!.visible,
        false,
      );
    });
    testWidgets(
      'Hidden by the lock, it stays built and the recording goes on',
      (t) async {
        final home = Directory.systemTemp.createTempSync('sidebar-lock');
        addTearDown(() => home.deleteSync(recursive: true));
        const size = Size(1280, 720);
        final world = CaptureWorld();
        final displays = r.screenLayout(size);
        final c = r.container(
          displays: displays,
          capture: world,
          paths: RuntimePaths(environment: {'HOME': home.path}),
        );
        addTearDown(c.dispose);
        final locked = ValueNotifier(false);
        addTearDown(locked.dispose);
        // The SDK's own host, which is what hides a surface.
        await t.pumpWidget(
          r.app(
            c,
            ValueListenableBuilder(
              valueListenable: locked,
              builder: (_, locked, _) => ShellSurfacePlane(
                entries: resolveShellSurfaces(
                  const [RecordingSurface()],
                  [r.screenEnvironment(displays, locked: locked)],
                ),
                layer: ShellSurfaceLayer.aboveWindows,
                services: r.Services(),
              ),
            ),
            size: size,
          ),
        );
        final recording = c.read(recordingProvider.notifier);
        final whole = recording.start(
          monitor: 1,
          colors: const RegionColors(cover: Colors.black, border: Colors.white),
        );
        Future<void> until(bool Function() done) async {
          for (var i = 0; i < 100 && !done(); i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await t.pump(const Duration(milliseconds: 20));
          }
          expect(done(), true);
        }

        RecordingStep step() => c.read(recordingProvider).step;
        await until(() => step() == RecordingStep.recording);
        await t.pump();
        expect(chipFinder.hitTestable(), findsOneWidget);
        locked.value = true;
        // Far longer than a chip may be gone, and than the fade.
        expect(const RecordingPace().chip, const Duration(seconds: 2));
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 500));
        }
        expect(chipFinder, findsNothing, reason: 'not on the lock screen');
        expect(find.byType(RecordingChip, skipOffstage: false), findsOneWidget);
        expect(chipPresence.on(1), true);
        expect((step(), world.runs.single.stops), (RecordingStep.recording, 0));
        expect(world.notices, isEmpty);
        locked.value = false;
        await r.settle(t);
        await t.tap(inChip('Stop'));
        await until(() => world.notices.isNotEmpty);
        await whole;
        expect(world.notices.single.title, 'Recording saved');
      },
    );
    test('Keeps out of the recorded area where it can', () {
      const size = Size(1280, 720);
      final displays = r.screenLayout(size, bar: 40);
      final e = r.screenEnvironment(displays);
      Rect chip([Rect? region]) => chipRect(e, displays, region: region);
      final usual = chip();
      expect(usual, const Rect.fromLTWH(490, 45, 300, 48));
      expect(chip(const Rect.fromLTWH(0, 200, 300, 200)), usual);
      for (final region in const [
        Rect.fromLTWH(400, 0, 400, 300),
        Rect.fromLTWH(400, 0, 400, 720),
        Rect.fromLTWH(0, 0, 1280, 500),
      ]) {
        final at = chip(region);
        expect(at.overlaps(region), false, reason: '$region');
        expect((Offset.zero & size).contains(at.bottomRight), true);
        expect(at.top, greaterThanOrEqualTo(45));
      }
      expect(chip(Offset.zero & size), usual, reason: 'nowhere else');
      // Two monitors side by side share one place for all regions.
      final narrow = r.screenLayout(const Size(280, 600));
      final small = chipRect(r.screenEnvironment(narrow), narrow);
      expect((small.left, small.width), (panelMargin, 280 - 2 * panelMargin));
    });
  });

  group('The buttons', () {
    testWidgets('Choosing Record starts nothing, pressing does', (t) async {
      final world = CaptureWorld();
      final recording = FixedRecording();
      final c = await show(
        t,
        capture: world,
        overrides: [recordingProvider.overrideWith(() => recording)],
      );
      await open(t);
      expect(base.pressable('Take screenshot · Full screen'), findsOneWidget);
      await tap(t, 'Capture options');
      expect(find.text(noRecording), findsNothing);
      await t.tap(
        find.descendant(
          of: find.byType(CaptureMenu),
          matching: base.pressable('Record'),
        ),
      );
      await r.settle(t);
      expect(recording.calls, isEmpty);
      expect(c.read(captureProvider).mode, CaptureMode.record);
      await t.tapAt(const Offset(40, 900));
      await r.settle(t);
      await tap(t, 'Start recording · Full screen');
      expect(recording.calls, ['start 1']);
      expect(world.calls, isEmpty);
    });
    testWidgets('Turn into Stop, and the gear stays', (t) async {
      final recording = FixedRecording();
      await show(
        t,
        overrides: [
          recordingProvider.overrideWith(() => recording),
          captureClockProvider.overrideWithValue(
            () => noon.add(const Duration(seconds: 75)),
          ),
        ],
      );
      await open(t);
      final gear = t.getRect(base.pressable('Capture settings'));
      expect(base.hint('Capture options'), findsOneWidget);
      recording.put(at(RecordingStep.preparing));
      await r.settle(t);
      await tap(t, 'Preparing capture… Cancel');
      recording.put(at(RecordingStep.recording));
      await r.settle(t);
      expect(t.getSize(base.pressable('Stop recording')), const Size(80, 40));
      expect(find.text('01:15'), findsOneWidget);
      expect(t.getRect(base.pressable('Capture settings')), gear);
      expect(base.hint('Capture options'), findsNothing);
      await tap(t, 'Stop recording');
      expect(recording.calls, ['cancel', 'stop']);
      recording.put(at(RecordingStep.saving));
      await r.settle(t);
      expect(
        t.widget<Pressable>(base.pressable('Saving recording…')).onTap,
        null,
      );
      await tap(t, 'Capture settings');
      expect(find.byType(CaptureScreen), findsOneWidget);
    });
    testWidgets('Force stop waits 600ms here too, and says what is kept', (
      t,
    ) async {
      final recording = FixedRecording();
      await show(
        t,
        overrides: [recordingProvider.overrideWith(() => recording)],
      );
      await open(t);
      const kept =
          'Force stop. The recorder has not ended, and the file may be '
          'incomplete.';
      const none =
          'Force stop. The recorder has not ended, and no file is kept.';
      RecordingState late(
        DateTime? started, [
        StopControl control = StopControl.warning,
      ]) => RecordingState(
        step: started == null ? RecordingStep.starting : RecordingStep.saving,
        monitor: 1,
        started: started,
        slow: true,
        stopControl: control,
      );
      final gear = t.getRect(base.pressable('Capture settings'));
      for (final (state, text) in [
        (late(noon), kept),
        (late(noon, StopControl.waiting), kept),
        (late(noon, StopControl.failed), kept),
        (late(null), none),
      ]) {
        // Not the same state twice: only a change arms it anew.
        recording.put(at(RecordingStep.recording));
        await t.pump();
        recording.calls.clear();
        recording.put(state);
        await t.pump();
        final button = base.pressable(text);
        expect(button, findsOneWidget);
        await t.tap(button);
        await t.pump(const Duration(milliseconds: 550));
        await t.tap(button);
        expect(recording.calls, isEmpty, reason: '$state');
        await t.pump(const Duration(milliseconds: 60));
        await t.tap(button);
        expect(recording.calls, ['force'], reason: '$state');
        expect(t.getRect(base.pressable('Capture settings')), gear);
      }
      recording.put(late(noon));
      await t.pump(const Duration(milliseconds: 601));
      recording.put(late(noon, StopControl.failed));
      await t.pump();
      expect(t.widget<Pressable>(base.pressable(kept)).onTap, null);
      // Closing the panel in between leaves nothing behind.
      recording.put(const RecordingState());
      await t.pump();
      expect(t.takeException(), isNull);
    });
    testWidgets('A press takes the panel away, shows Stop and saves', (
      t,
    ) async {
      final home = Directory.systemTemp.createTempSync('sidebar-rec');
      addTearDown(() => home.deleteSync(recursive: true));
      final world = CaptureWorld();
      final seen = <(int, int)>[];
      world
        ..leaves = (() => hidePanel(barrier: () async {}))
        ..begin = (run) {
          seen.add((
            find.byType(SidebarPanel).evaluate().length,
            chipFinder.evaluate().length,
          ));
          run.file.writeAsBytesSync(mp4Start);
        };
      final c = await show(
        t,
        size: const Size(1280, 720),
        capture: world,
        chip: true,
        clock: () => noon,
        paths: RuntimePaths(environment: {'HOME': home.path}),
      );
      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 100 && !done(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        expect(done(), true);
      }

      await open(t);
      c.read(captureProvider.notifier).chooseMode(CaptureMode.record);
      await r.settle(t);
      await t.tap(base.pressable('Start recording · Full screen'));
      await until(
        () => c.read(recordingProvider).step == RecordingStep.recording,
      );
      await t.pump();
      expect(seen, [(0, 1)]);
      expect(sidebar.opened, false);
      await t.tap(inChip('Stop'));
      await until(() => world.notices.isNotEmpty);
      await t.pump();
      expect(world.notices.single.title, 'Recording saved');
      expect(chipFinder, findsNothing);
      expect(
        Directory('${home.path}/Videos/Recordings').listSync(),
        hasLength(1),
      );
    });
  });

  group('The tab', () {
    testWidgets('Saves each choice at once', (t) async {
      final c = await tab(t);
      expect(find.textContaining('/Videos/Recordings'), findsOneWidget);
      expect(find.text('System default (MP4)'), findsOneWidget);
      await t.tap(row('Display,'));
      await r.settle(t);
      await t.tap(row('out1'));
      await r.settle(t);
      expect(saved(c, recordingDisplay.id), 'out1');
      expect(row('Display, out1'), findsOneWidget);
      expect(row('Sidebar display'), findsNothing);

      Future<void> flip(String label) async {
        final it = find.widgetWithText(SwitchRow, label);
        await t.ensureVisible(it);
        await t.tap(it);
        await r.settle(t);
      }

      await flip('System audio');
      expect(saved(c, recordSystem.id), true);
      expect(row('Source, Default output (Test speakers)'), findsOneWidget);
      await flip('Microphone / headset');
      expect(
        (saved(c, recordSystem.id), saved(c, recordMicrophone.id)),
        (true, true),
      );
      await flip('System audio');
      expect(
        (saved(c, recordSystem.id), saved(c, recordMicrophone.id)),
        (false, true),
      );
      // There is no default microphone in this test.
      await t.ensureVisible(row('Source, Audio source unavailable'));
      await t.tap(row('Source, Audio source unavailable'));
      await load(t);
      expect(base.pressable('Test screen'), findsNothing);
      await t.ensureVisible(base.pressable('Test headset'));
      await tap(t, 'Test headset');
      expect(saved(c, recordMicrophoneSource.id), 'test.headset');
      expect(row('Source, Test headset'), findsOneWidget);
      await t.ensureVisible(base.pressable('Region'));
      await tap(t, 'Region');
      expect(saved(c, recordingArea.id), 'region');
      expect(saved(c, screenshotArea.id), null);
      await flip('Show pointer');
      expect(saved(c, recordPointer.id), false);
    });
    testWidgets('A source chosen while its sound is off says so', (t) async {
      final c = await tab(t);
      final note = find.text('Turn on Microphone / headset to record this.');
      final source = row('Source, Audio source unavailable');
      await t.ensureVisible(source);
      await t.tap(source);
      await load(t);
      expect(note, findsOneWidget);
      await t.ensureVisible(base.pressable('Test headset'));
      await tap(t, 'Test headset');
      expect(saved(c, recordMicrophone.id), null, reason: 'never by itself');
      save(c, recordMicrophone.id, true);
      await t.tap(row('Source, Test headset'));
      await load(t);
      expect(note, findsNothing);
    });
    testWidgets('Only the folder can be changed while it records', (t) async {
      final world = CaptureWorld()
        ..dialog = (Completer()..complete('/nonexistent/other'));
      await tab(
        t,
        world: world,
        recording: FixedRecording(at(RecordingStep.recording)),
      );
      expect(find.textContaining('A recording is in progress'), findsOneWidget);
      expect(t.widget<Pressable>(row('Display,')).onTap, null);
      for (final label in [
        'System audio',
        'Microphone / headset',
        'Show pointer',
      ]) {
        expect(
          t.widget<SwitchRow>(find.widgetWithText(SwitchRow, label)).onChanged,
          null,
        );
      }
      expect(t.widget<Pressable>(row('Save recordings to')).onTap, isNotNull);
    });
    testWidgets('A problem leads to the choice that solves it', (t) async {
      final world = CaptureWorld();
      final c = await tab(t, world: world);
      save(c, recordMicrophone.id, true);
      unawaited(
        c
            .read(captureProvider.notifier)
            .report(
              CaptureMode.record,
              CaptureProblem.microphoneLost,
              hidden: false,
            ),
      );
      await r.settle(t);
      expect(find.text('Microphone disconnected'), findsOneWidget);
      await tap(t, 'Choose source');
      await load(t);
      expect(base.pressable('Test microphone'), findsOneWidget);
      expect(saved(c, recordMicrophoneSource.id), null);
      // The other tab has nothing to do with it.
      await tap(t, 'Screenshot');
      expect(find.text('Microphone disconnected'), findsNothing);
    });
    testWidgets('Says when the recorder is not there', (t) async {
      await tab(t, world: CaptureWorld()..recorder = false);
      expect(find.text(noRecording), findsOneWidget);
      expect(
        find.text('Install gpu-screen-recorder to record.'),
        findsOneWidget,
      );
    });
    testWidgets('Sources that cannot be read are not guessed', (t) async {
      await tab(t, world: CaptureWorld()..audio = null);
      final it = row('Source, ').first;
      await t.ensureVisible(it);
      await t.tap(it);
      await load(t);
      expect(find.text('The audio sources could not be read.'), findsOneWidget);
    });
  });

  testWidgets('A row that is off has no text stronger than its title', (
    t,
  ) async {
    await tab(t, recording: FixedRecording(at(RecordingStep.recording)));
    var checked = 0;
    for (final e in find.byType(Pressable).evaluate()) {
      final button = e.widget as Pressable;
      if (button.onTap != null) continue;
      for (final l
          in find
              .descendant(
                of: find.byWidget(button),
                matching: find.byType(RichText),
              )
              .evaluate()) {
        final style = (l.widget as RichText).text.style!;
        if (style.fontFamily?.contains('Icons') ?? false) continue;
        expect(style.color!.a, closeTo(0.62, 0.01), reason: button.label);
        checked++;
      }
    }
    expect(checked, greaterThan(5));
  });

  group('Captures', () {
    for (final (name, size, dark, text) in [
      ('chip-dark-1280', const Size(1280, 760), true, 1.0),
      ('chip-light-saving', const Size(1280, 760), false, 1.0),
      ('chip-dark-starting', const Size(900, 300), true, 1.0),
      ('chip-light-large-text', const Size(1280, 760), false, 1.6),
      ('menu-dark-record', const Size(520, 760), true, 1.0),
      ('tab-dark', const Size(520, 960), true, 1.0),
      ('tab-light-sources', const Size(520, 960), false, 1.0),
      ('tab-light-problem', const Size(520, 720), false, 1.0),
      ('tab-dark-recording', const Size(520, 960), true, 1.0),
      ('tab-light-large-text', const Size(520, 960), false, 1.6),
    ]) {
      testWidgets(name, (t) async {
        final home = Directory.systemTemp.createTempSync('sidebar-recording');
        addTearDown(() => home.deleteSync(recursive: true));
        await t.runAsync(
          () => writePicture('${home.path}/banner.png', Colors.teal),
        );
        final chip = name.startsWith('chip');
        final c = await show(
          t,
          size: size,
          dark: dark,
          textScale: text,
          bar: chip ? 36 : 0,
          chip: chip,
          filled: true,
          populated: true,
          paths: RuntimePaths(environment: const {'HOME': '/home/someone'}),
          overrides: [
            captureClockProvider.overrideWithValue(
              () => noon.add(const Duration(minutes: 3, seconds: 7)),
            ),
            recordingProvider.overrideWith(
              () => FixedRecording(
                name.endsWith('saving')
                    ? at(RecordingStep.saving)
                    : name.endsWith('starting')
                    ? at(RecordingStep.starting)
                    : chip || name.endsWith('recording')
                    ? at(RecordingStep.recording)
                    : const RecordingState(),
              ),
            ),
          ],
        );
        save(c, banner.id, '${home.path}/banner.png');
        save(c, profileName.id, 'Test person');
        if (!name.endsWith('starting')) await open(t);
        await load(t);
        if (name.startsWith('menu')) {
          c.read(captureProvider.notifier).chooseMode(CaptureMode.record);
          await r.settle(t);
          await tap(t, 'Capture options');
        } else if (name.startsWith('tab')) {
          save(c, recordSystem.id, true);
          await tap(t, 'Capture settings');
          await tap(t, 'Recording');
          await load(t);
          if (name.endsWith('sources')) {
            await t.tap(row('Source, Default output'));
          } else if (name.endsWith('problem')) {
            unawaited(
              c
                  .read(captureProvider.notifier)
                  .report(
                    CaptureMode.record,
                    CaptureProblem.systemLost,
                    hidden: false,
                  ),
            );
          }
          await r.settle(t);
        }
        await load(t);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/recording/$name.png'),
        );
        expect(t.takeException(), null);
      });
    }
  });
}
