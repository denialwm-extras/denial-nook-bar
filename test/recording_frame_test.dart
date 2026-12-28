// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:licorice_nook_bar/options.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/look.dart';
import 'package:licorice_nook_bar/recording_chip.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'first_page_test.dart' as page;
import 'polish_test.dart' as polish;
import 'recording_page_test.dart' as chip;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

class Control extends chip.FixedRecording {
  @override
  void keepWaiting() => put(
    RecordingState(
      step: RecordingStep.saving,
      monitor: 1,
      slow: true,
      stopControl: StopControl.waiting,
    ),
  );
}

void main() {
  setUpAll(base.loadReviewFonts);
  setUp(
    () =>
        TestWidgetsFlutterBinding.ensureInitialized().resamplingEnabled = false,
  );
  tearDown(() {
    sidebar
      ..held = false
      ..close();
  });
  for (final scale in [1.0, 1.6, 2.0]) {
    testWidgets('Move resize cancel and reset preserve presence at $scale', (
      t,
    ) async {
      final control = Control();
      final c = await page.show(
        t,
        size: const Size(1280, 720),
        chip: true,
        textScale: scale,
        dpr: 1,
        overrides: [recordingProvider.overrideWith(() => control)],
      );
      control.put(chip.at(RecordingStep.recording));
      await t.pump();
      final identity = t.state(chip.chipFinder);
      final first = t.getRect(chip.chipFinder);
      final gesture = await t.startGesture(
        first.topLeft + const Offset(50, 24),
      );
      await gesture.moveBy(const Offset(60, 60));
      await t.pump();
      expect(
        t.getRect(chip.chipFinder).topLeft,
        first.topLeft + const Offset(60, 60),
      );
      expect(t.state(chip.chipFinder), same(identity));
      expect(chipPresence.on(1), true);
      expect(
        recordingControlPlace.read(c.read(shellSettingsProvider)),
        isEmpty,
        reason: 'only release persists',
      );
      await gesture.up();
      await t.pump();
      final saved = recordingControlPlace.read(c.read(shellSettingsProvider));
      expect(jsonDecode(saved), isNotEmpty);
      final moved = t.getRect(chip.chipFinder);
      final resize = await t.startGesture(
        moved.bottomRight - const Offset(1, 1),
      );
      await resize.moveBy(const Offset(60, 8));
      await t.pump();
      await resize.up();
      await t.pump();
      expect(t.getRect(chip.chipFinder).size, Size(moved.width + 60, 56));
      expect(t.state(chip.chipFinder), same(identity));
      final beforeCancel = t.getRect(chip.chipFinder);
      final canceled = await t.startGesture(
        beforeCancel.topLeft + const Offset(50, 24),
      );
      await canceled.moveBy(const Offset(-120, 20));
      await t.pump();
      await canceled.cancel();
      await t.pump();
      expect(t.getRect(chip.chipFinder), beforeCancel);
      sidebar.open(1);
      await r.settle(t);
      expect(chipPresence.on(1), true);
      expect(t.state(chip.chipFinder), same(identity));
      sidebar.close();
      await r.settle(t);
      expect(t.getRect(chip.chipFinder), beforeCancel);
      final at = t.getRect(chip.chipFinder).topLeft + const Offset(50, 24);
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 70));
      await t.tapAt(at);
      await t.pump();
      expect(
        recordingControlPlace.read(c.read(shellSettingsProvider)),
        isEmpty,
      );
      expect(t.state(chip.chipFinder), same(identity));
      expect(control.calls, isEmpty);
      expect(t.takeException(), isNull);
      control.put(const RecordingState());
      await t.pump();
    });
  }
  for (final scale in [1.0, 1.15, 1.3, 1.5, 1.6, 1.8, 2.0]) {
    testWidgets('Every warning card fits at $scale', (t) async {
      final control = Control();
      await page.show(
        t,
        size: const Size(1280, 720),
        chip: true,
        textScale: scale,
        dpr: 1,
        overrides: [recordingProvider.overrideWith(() => control)],
      );
      for (final mode in StopControl.values) {
        control.put(
          RecordingState(
            step: RecordingStep.saving,
            monitor: 1,
            slow: true,
            stopControl: mode,
          ),
        );
        await t.pump(const Duration(milliseconds: 601));
        expect(t.takeException(), isNull, reason: '$mode');
      }
      control.put(const RecordingState());
      await t.pump();
    });
  }
  testWidgets('A saved place comes back with the next recording', (t) async {
    final control = Control();
    final c = await page.show(
      t,
      size: const Size(1280, 720),
      chip: true,
      dpr: 1,
      overrides: [recordingProvider.overrideWith(() => control)],
    );
    control.put(chip.at(RecordingStep.recording));
    await t.pump();
    final gesture = await t.startGesture(
      t.getRect(chip.chipFinder).topLeft + const Offset(50, 24),
    );
    await gesture.moveBy(const Offset(-200, 300));
    await gesture.up();
    await t.pump();
    final moved = t.getRect(chip.chipFinder);
    control.put(const RecordingState());
    await t.pump();
    expect(chip.chipFinder, findsNothing);
    control.put(chip.at(RecordingStep.recording));
    await t.pump();
    expect(t.getRect(chip.chipFinder), moved);
    expect(
      recordingControlPlace.read(c.read(shellSettingsProvider)),
      isNotEmpty,
    );
    control.put(const RecordingState());
    await t.pump();
  });
  testWidgets('Warning waits 600ms and never unmounts the control', (t) async {
    final control = Control();
    await page.show(
      t,
      size: const Size(1280, 720),
      chip: true,
      dpr: 1,
      overrides: [recordingProvider.overrideWith(() => control)],
    );
    control.put(chip.at(RecordingStep.recording));
    await t.pump();
    final identity = t.state(chip.chipFinder);
    control.put(
      const RecordingState(step: RecordingStep.saving, monitor: 1, slow: true),
    );
    await t.pump();
    await t.tap(base.pressable('Force stop'));
    await t.pump();
    expect(control.calls, isEmpty);
    await t.pump(const Duration(milliseconds: 601));
    await t.tap(base.pressable('Keep waiting'));
    await t.pump();
    expect(t.state(chip.chipFinder), same(identity));
    expect(chipPresence.on(1), true);
    await t.tap(base.pressable('Force stop'));
    await t.pump();
    expect(control.calls, isEmpty, reason: 'a double click stays harmless');
    await t.pump(const Duration(milliseconds: 601));
    await t.tap(base.pressable('Force stop'));
    await t.pump();
    expect(control.calls, ['force']);
    control.put(const RecordingState());
    await t.pump();
    expect(t.takeException(), isNull);
  });

  RecordingState late(StopControl mode, {bool begun = true}) => RecordingState(
    step: begun ? RecordingStep.saving : RecordingStep.starting,
    monitor: 1,
    started: begun ? chip.noon : null,
    slow: true,
    stopControl: mode,
  );
  Future<(ProviderContainer, Control)> scene(
    WidgetTester t, {
    double scale = 1,
    Duration past = const Duration(hours: 1, minutes: 1, seconds: 5),
  }) async {
    final control = Control();
    final c = await page.show(
      t,
      size: const Size(1280, 720),
      chip: true,
      textScale: scale,
      dpr: 1,
      overrides: [
        recordingProvider.overrideWith(() => control),
        captureClockProvider.overrideWithValue(() => chip.noon.add(past)),
      ],
    );
    return (c, control);
  }

  Future<void> show(WidgetTester t, Control control, RecordingState now) async {
    control.put(now);
    await t.pump();
    await t.pump(const Duration(milliseconds: 601));
  }

  Future<void> drag(WidgetTester t, Offset from, Offset by) async {
    final g = await t.startGesture(from);
    await g.moveBy(by);
    await t.pump();
    await g.up();
    await t.pump();
  }

  Future<void> end(WidgetTester t, Control control) async {
    expect(t.takeException(), isNull);
    control.put(const RecordingState());
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  }

  String saved(ProviderContainer c) =>
      recordingControlPlace.read(c.read(shellSettingsProvider));
  Rect at(WidgetTester t) => t.getRect(chip.chipFinder);
  const area = Rect.fromLTRB(9, 5, 1275, 715);

  /// Every text is whole: in its box, on its lines and not cut by the chip.
  void whole(WidgetTester t, String reason) {
    for (final e
        in find
            .descendant(of: chip.chipFinder, matching: find.byType(RichText))
            .evaluate()) {
      final box = e.renderObject! as RenderParagraph;
      final text = box.text.toPlainText();
      expect(box.didExceedMaxLines, false, reason: '$reason: $text');
      expect(
        box.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(box.size.width + 0.01),
        reason: '$reason: $text',
      );
      expect(
        box.getMaxIntrinsicHeight(box.size.width),
        lessThanOrEqualTo(box.size.height + 0.01),
        reason: '$reason: $text is as high as its place',
      );
      final r = box.localToGlobal(Offset.zero) & box.size;
      expect(at(t).expandToInclude(r), at(t), reason: '$reason: $text');
    }
  }

  for (final mode in ShellTransparencyMode.values) {
    for (final dark in [true, false]) {
      final theme = dark ? 'dark' : 'light';
      testWidgets('It is readable over the worst background, ${mode.name}, '
          '$theme', (t) async {
        t.view
          ..physicalSize = const Size(400, 300)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final control = Control();
        final c = r.container(
          overrides: [
            recordingProvider.overrideWith(() => control),
            captureClockProvider.overrideWithValue(() => chip.noon),
          ],
        );
        addTearDown(c.dispose);
        await t.pumpWidget(
          r.app(
            c,
            ColoredBox(
              color: dark ? Colors.white : Colors.black,
              child: const Center(
                child: SizedBox(width: 340, child: RecordingChip(monitor: 1)),
              ),
            ),
            dark: dark,
            dpr: 1,
            size: const Size(400, 300),
            mode: mode,
          ),
        );
        final root = t.element(chip.chipFinder);
        final low = <String>[];
        Future<void> check(String when, RecordingState now) async {
          control.put(now);
          await t.pump();
          // Until the buttons answer and have their color.
          await t.pump(const Duration(milliseconds: 601));
          await t.pump(const Duration(milliseconds: 400));
          final p = await polish.shoot(t);
          final found = polish.texts(t, p, root);
          expect(found, isNotEmpty, reason: when);
          final look = SidebarLook.of(root);
          for (final MapEntry(:key, :value) in found.entries) {
            if (value < 4.5) low.add('$when: $key $value');
          }
          // The dot and the warning sign.
          final red = r.contrast(look.colors.error, p.most(at(t)));
          if (red < 3) low.add('$when: red $red');
        }

        for (final step in [
          RecordingStep.starting,
          RecordingStep.recording,
          RecordingStep.saving,
        ]) {
          await check(step.name, chip.at(step));
        }
        for (final mode in StopControl.values) {
          await check(mode.name, late(mode));
        }
        expect(low, isEmpty);
        await end(t, control);
      });
    }
  }
  for (final scale in [1.0, 1.15, 1.3, 1.6, 2.0]) {
    testWidgets('Everything fits the smallest control at $scale', (t) async {
      final (_, control) = await scene(t, scale: scale);
      await show(t, control, chip.at(RecordingStep.recording));
      for (final by in const [Offset(-400, -40), Offset(-400, 40)]) {
        await drag(t, at(t).bottomRight - const Offset(1, 1), by);
        final small = at(t);
        expect(small.height, by.dy < 0 ? 40 : 64);
        expect(small.width, lessThan(300));
        final stop = t.getRect(chip.inChip('Stop recording'));
        expect(stop.width, greaterThanOrEqualTo(44));
        expect(stop.height, small.height - 8);
        expect(small.expandToInclude(stop), small);
        whole(t, 'recording');
        await show(t, control, chip.at(RecordingStep.starting));
        expect(chip.inChip('Cancel'), findsOneWidget);
        whole(t, 'starting');
        await show(t, control, chip.at(RecordingStep.saving));
        expect(find.textContaining('Saving'), findsOneWidget);
        whole(t, 'saving');
        for (final mode in StopControl.values) {
          await show(t, control, late(mode));
          expect(area.expandToInclude(at(t)), area, reason: '$mode');
          whole(t, '$mode');
        }
        await show(t, control, chip.at(RecordingStep.recording));
        expect(at(t), small, reason: 'a warning leaves the size alone');
      }
      await end(t, control);
    });
    testWidgets('A warning at any edge is inside, as high as its text at '
        '$scale', (t) async {
      final (_, control) = await scene(t, scale: scale);
      for (final corner in const [
        Offset(-900, -900),
        Offset(900, -900),
        Offset(900, 900),
        Offset(-900, 900),
      ]) {
        await show(t, control, chip.at(RecordingStep.recording));
        await drag(t, at(t).topLeft + const Offset(50, 24), corner);
        final line = at(t);
        for (final begun in [true, false]) {
          for (final mode in StopControl.values) {
            await show(t, control, late(mode, begun: begun));
            expect(area.expandToInclude(at(t)), area, reason: '$mode $corner');
            whole(t, '$mode');
            if (mode == StopControl.waiting) continue;
            final last = mode == StopControl.forcing
                ? find.text('Checking that the recorder has ended.')
                : base.pressable(
                    mode == StopControl.failed ? 'Try again' : 'Force stop',
                  );
            expect(
              at(t).bottom - t.getRect(last).bottom,
              closeTo(12, 0.01),
              reason: 'no empty rest under $mode',
            );
          }
        }
        await show(t, control, chip.at(RecordingStep.recording));
        expect(at(t), line);
      }
      await end(t, control);
    });
  }

  testWidgets('A dragged warning becomes a line again and is not saved', (
    t,
  ) async {
    final (c, control) = await scene(t);
    await show(t, control, chip.at(RecordingStep.recording));
    await drag(t, at(t).topLeft + const Offset(50, 24), const Offset(0, 200));
    final place = saved(c);
    expect(jsonDecode(place), isNotEmpty);
    await show(t, control, late(StopControl.warning));
    final card = at(t);
    await drag(t, card.topLeft + const Offset(50, 20), const Offset(-300, 90));
    expect(at(t), card.shift(const Offset(-300, 90)));
    // Its buttons do not drag.
    final before = at(t);
    await drag(
      t,
      t.getCenter(base.pressable('Keep waiting')),
      const Offset(80, 80),
    );
    expect(at(t), before);
    // Nor do its edges resize.
    await drag(t, before.centerRight, const Offset(60, 0));
    expect(at(t), before.shift(const Offset(60, 0)));
    final moved = at(t).topLeft;
    await t.tap(base.pressable('Keep waiting'));
    await t.pump();
    expect(at(t).topLeft, moved);
    expect(at(t).height, 48);
    await drag(t, at(t).topLeft + const Offset(60, 24), const Offset(0, -90));
    expect(at(t).height, 48);
    expect(saved(c), place, reason: 'only the control itself is remembered');
    await show(t, control, chip.at(RecordingStep.recording));
    expect(at(t).size, const Size(300, 48));
    expect(control.calls, isEmpty);
    await end(t, control);
  });

  testWidgets('All but the button drags, and the button only stops', (t) async {
    final (_, control) = await scene(t);
    await show(t, control, chip.at(RecordingStep.recording));
    await drag(t, at(t).centerRight, const Offset(-400, 0));
    final small = at(t);
    expect(small.width, lessThan(150));
    final stop = t.getRect(chip.inChip('Stop recording'));
    // Right beside the button.
    await drag(t, stop.centerLeft - const Offset(4, 0), const Offset(0, 100));
    expect(at(t), small.shift(const Offset(0, 100)));
    // Dragged off the button: neither moved nor stopped.
    await drag(
      t,
      t.getCenter(chip.inChip('Stop recording')),
      const Offset(0, 100),
    );
    expect(at(t), small.shift(const Offset(0, 100)));
    expect(control.calls, isEmpty);
    // Less than 6 is a click.
    await drag(t, at(t).topLeft + const Offset(30, 20), const Offset(4, 3));
    expect(at(t), small.shift(const Offset(0, 100)));
    await t.tap(chip.inChip('Stop recording'));
    expect(control.calls, ['stop']);
    await end(t, control);
  });

  testWidgets(
    'Beside the open sidebar it waits, can be pressed and comes back',
    (t) async {
      final (c, control) = await scene(t);
      await show(t, control, chip.at(RecordingStep.recording));
      await drag(
        t,
        at(t).topLeft + const Offset(50, 24),
        const Offset(-450, 300),
      );
      final own = at(t);
      final place = saved(c);
      sidebar.open(1);
      await r.settle(t);
      final aside = at(t);
      expect(aside.left, greaterThan(own.left + 100));
      // A press alone does not send it under the panel.
      final g = await t.startGesture(aside.topLeft + const Offset(50, 24));
      await t.pump();
      expect(at(t), aside);
      await g.moveBy(const Offset(100, 50));
      await t.pump();
      expect(at(t), aside.shift(const Offset(100, 50)));
      await g.cancel();
      await r.settle(t);
      expect(sidebar.opened, false, reason: 'the press was outside of it');
      expect(at(t), own, reason: 'a cancelled drag leaves no trace');
      expect(saved(c), place);
      // Stop closes the sidebar too, and must not miss for that.
      sidebar.open(1);
      await r.settle(t);
      final stop = t.getCenter(chip.inChip('Stop'));
      final press = await t.startGesture(stop);
      await r.settle(t);
      expect(sidebar.opened, false);
      expect(t.getCenter(chip.inChip('Stop')), stop);
      await press.up();
      await r.settle(t);
      expect(control.calls, ['stop']);
      expect(at(t), own);
      await end(t, control);
    },
  );

  testWidgets('A saved place makes way for the region of one recording', (
    t,
  ) async {
    final (c, control) = await scene(t);
    await show(t, control, chip.at(RecordingStep.recording));
    await drag(t, at(t).topLeft + const Offset(50, 24), const Offset(0, 300));
    final own = at(t);
    final place = saved(c);
    await show(t, control, const RecordingState());
    final region = own.inflate(40);
    await show(t, control, chip.at(RecordingStep.recording, region: region));
    expect(at(t).overlaps(region), false);
    expect(area.expandToInclude(at(t)), area);
    expect(saved(c), place);
    // The person may still put it there.
    await drag(
      t,
      at(t).topLeft + const Offset(50, 24),
      own.topLeft - at(t).topLeft,
    );
    expect(at(t), own);
    await show(t, control, const RecordingState());
    await show(t, control, chip.at(RecordingStep.recording));
    expect(at(t), own);
    await end(t, control);
  });

  testWidgets('Resting on the time says how to move it', (t) async {
    final (_, control) = await scene(t);
    await show(t, control, chip.at(RecordingStep.recording));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at(t).topLeft + const Offset(50, 24));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Drag to move. Drag an edge to resize.'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await end(t, control);
  });

  testWidgets('Force stop has the color of an error on the line too', (
    t,
  ) async {
    final (_, control) = await scene(t);
    await show(t, control, late(StopControl.waiting));
    final button = t.widget<Pressable>(base.pressable('Force stop'));
    final colors = Theme.of(t.element(chip.chipFinder)).colorScheme;
    expect((button.color, button.foreground), (colors.error, colors.onError));
    await end(t, control);
  });

  testWidgets('Resized by fractions and left in a corner, it is remembered', (
    t,
  ) async {
    final (c, control) = await scene(t);
    final lost = <String>[];
    for (final corner in const [
      Offset(-1500, -1500),
      Offset(1500, -1500),
      Offset(-1500, 1500),
      Offset(1500, 1500),
    ]) {
      for (var i = 0; i < 12; i++) {
        control.put(chip.at(RecordingStep.recording));
        await t.pump();
        // Whole pixels of a screen at 150%.
        await drag(
          t,
          at(t).bottomRight - const Offset(1, 1),
          Offset((10 + i * 11) / 1.5, (6 + i) / 1.5),
        );
        await drag(t, at(t).topLeft + const Offset(50, 20), corner);
        final left = at(t);
        control.put(const RecordingState());
        await t.pump();
        control.put(chip.at(RecordingStep.recording));
        await t.pump();
        final again = at(t);
        if ((again.topLeft - left.topLeft).distance > 0.001 ||
            (again.bottomRight - left.bottomRight).distance > 0.001) {
          lost.add('$left came back as $again: ${saved(c)}');
        }
        c
            .read(shellSettingsProvider.notifier)
            .setPluginOption(recordingControlPlace.id, '');
        control.put(const RecordingState());
        await t.pump();
      }
    }
    expect(lost, isEmpty);
    await end(t, control);
  });

  testWidgets('A bad place of another monitor is dropped alone', (t) async {
    final (c, control) = await scene(t);
    const good = {
      'w': 300.0,
      'h': 48.0,
      'r': false,
      'b': true,
      'x': 20.0,
      'y': 30.0,
    };
    final here = 'out1';
    c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(
          recordingControlPlace.id,
          jsonEncode({
            'bad': {...good, 'y': -1.1e-13},
            here: good,
            'other': good,
          }),
        );
    await show(t, control, chip.at(RecordingStep.recording));
    expect(at(t).bottomLeft, area.bottomLeft + const Offset(20, -30));
    await drag(t, at(t).topLeft + const Offset(50, 20), const Offset(60, 0));
    final now = jsonDecode(saved(c)) as Map;
    expect(now.keys, unorderedEquals([here, 'other']));
    expect(now['other'], good);
    expect((now[here] as Map)['x'], 80);
    await end(t, control);
  });

  testWidgets('The opposite edge stays when an edge is pulled off the area', (
    t,
  ) async {
    final (_, control) = await scene(t);
    await show(t, control, chip.at(RecordingStep.recording));
    // At its first place it is right below the bar.
    var before = at(t);
    await drag(t, before.topCenter + const Offset(0, 1), const Offset(0, -30));
    expect(at(t), before);
    await drag(t, before.topLeft + const Offset(50, 20), const Offset(900, 90));
    before = at(t);
    expect(before.right, area.right);
    await drag(
      t,
      before.centerRight - const Offset(1, 0),
      const Offset(180, 0),
    );
    expect(at(t), rectMoreOrLessEquals(before));
    await drag(t, before.topRight + const Offset(-1, 1), const Offset(180, -9));
    expect(at(t).bottomLeft, before.bottomLeft);
    expect(at(t).right, moreOrLessEquals(area.right));
    expect(at(t).height, 57);
    await end(t, control);
  });

  testWidgets('The Recording tab resets it, once there is something', (
    t,
  ) async {
    final c = await chip.tab(t);
    final reset = base.pressable('Reset recording control');
    expect(reset, findsNothing);
    c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(recordingControlPlace.id, '{}');
    await r.settle(t);
    await t.ensureVisible(reset);
    await t.tap(reset);
    await r.settle(t);
    expect(saved(c), isEmpty);
    expect(reset, findsNothing);
  });
}
