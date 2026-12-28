// SPDX-License-Identifier: GPL-3.0-only
/// The capture buttons, their menu and the Capture page, used through the
/// whole panel. The screen is never read.
library;

import 'dart:async';
import 'dart:io';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:licorice_nook_bar/capture_control.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/capture_screen.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/header.dart';
import 'package:licorice_nook_bar/panel_presence.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'first_page_test.dart' show left, load, save, saved, show, writePicture;
import 'page_test.dart' show open, tap;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const main_ = 'Take screenshot · Full screen';
final menu = find.bySemanticsLabel('Capture options').last;
bool menuOpen(WidgetTester t) =>
    find.text('Enter to choose · Esc to close').evaluate().isNotEmpty;

/// The choice inside the menu.
Finder choice(String label) => find.descendant(
  of: find.byType(CaptureMenu),
  matching: base.pressable(label),
);

String? focused() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<Pressable>()
    ?.label;

Future<void> focus(WidgetTester t, String label) async {
  for (var i = 0; i < 60 && focused() != label; i++) {
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
  }
  expect(focused(), label);
}

void main() {
  setUpAll(base.loadReviewFonts);
  tearDown(() {
    sidebar
      ..held = false
      ..close();
  });

  group('Buttons', () {
    testWidgets('Sit on the profile row without moving the rest', (t) async {
      await show(t);
      await open(t);
      Rect at(String label) => t.getRect(base.pressable(label));
      final card = t.getRect(find.byType(HeaderCard));
      expect(card.left, closeTo(46 / 3, 1e-9));
      expect(card.width, closeTo(430, 1e-9));
      for (final (label, x, size) in [
        (main_, 211 + 1 / 3, 40.0),
        ('Capture options', 251 + 1 / 3, 40.0),
        ('Capture settings', 291 + 1 / 3, 40.0),
        ('Sidebar preferences', 331 + 1 / 3, 36.0),
        ('Denial Settings', 367 + 1 / 3, 36.0),
        ('Power', 403 + 1 / 3, 36.0),
      ]) {
        expect(at(label).left, closeTo(x, 1e-9), reason: label);
        expect(at(label).width, closeTo(size, 1e-9), reason: label);
        expect(at(label).height, closeTo(size, 1e-9), reason: label);
      }
      expect(card.height, closeTo(84 + 49.6, 1));
      final name = t.getRect(
        find.descendant(
          of: find.byType(HeaderCard),
          matching: find.byType(UptimeText),
        ),
      );
      expect(name.right, lessThanOrEqualTo(211 + 1 / 3));
    });
    testWidgets('A narrow panel gives them a row of their own', (t) async {
      await show(t, size: const Size(320, 900));
      await open(t);
      expect(t.takeException(), null);
      final power = t.getRect(base.pressable('Power'));
      expect(t.getRect(base.pressable(main_)).top, greaterThan(power.bottom));
    });
    testWidgets('A press takes the monitor the panel is on', (t) async {
      final world = CaptureWorld()..grim = false;
      final c = await show(t, capture: world);
      await open(t);
      expect(
        t
            .widget<Pressable>(
              base.pressable('Install grim to take screenshots'),
            )
            .onTap,
        null,
      );
      world.grim = true;
      c.invalidate(captureProgramsProvider);
      await r.settle(t);
      world.leaves = () async => false;
      await t.tap(base.pressable(main_));
      await load(t);
      // It cannot make a folder in a home that is not there.
      expect(c.read(captureProvider).problem, CaptureProblem.folder);
      expect(world.calls, isEmpty);
      expect(find.byType(CaptureScreen), findsOneWidget);
      expect(find.text('Folder unavailable'), findsOneWidget);
      await tap(t, 'Dismiss');
      expect(find.text('Folder unavailable'), findsNothing);
    });
  });

  group('Menu', () {
    testWidgets('Opens by the arrow, a right click and the keys', (t) async {
      final world = CaptureWorld();
      final c = await show(t, capture: world);
      await open(t);
      await tap(t, 'Capture options');
      expect(menuOpen(t), true);
      final card = t.getRect(menu);
      expect(card.width, 280);
      expect(card.height, greaterThanOrEqualTo(202));
      expect(
        card.top,
        closeTo(t.getRect(find.byType(CaptureControl).first).bottom + 8, 1e-9),
      );
      expect(focused(), 'Full screen');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      expect(menuOpen(t), false);
      expect(sidebar.opened, true, reason: 'Escape closes one thing');

      await focus(t, main_);
      for (final press in <Future<void> Function()>[
        () => t.sendKeyEvent(LogicalKeyboardKey.contextMenu),
        () async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.f10);
          await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        },
      ]) {
        await press();
        await r.settle(t);
        expect(menuOpen(t), true);
        expect(focused(), 'Full screen');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await r.settle(t);
        expect(focused(), main_, reason: 'the focus is back');
      }

      await t.tap(base.pressable(main_), buttons: kSecondaryButton);
      await r.settle(t);
      expect(menuOpen(t), true);
      await focus(t, 'Region');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.settle(t);
      expect(menuOpen(t), true, reason: 'choosing does not take it away');
      expect(c.read(captureProvider).area, CaptureArea.region);
      expect(world.calls, isEmpty, reason: 'nor does it capture');
      expect(saved(c, screenshotArea.id), null);
      expect(
        find.descendant(
          of: choice('Region'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      // Beside it.
      await t.tapAt(const Offset(40, 900));
      await r.settle(t);
      expect(menuOpen(t), false);
      expect(base.pressable('Take screenshot · Region'), findsOneWidget);
    });
    testWidgets('Recording is not offered as if it worked', (t) async {
      await show(t, capture: CaptureWorld()..recorder = false);
      await open(t);
      await tap(t, 'Capture options');
      final record = choice('Record. $noRecording');
      expect(t.widget<Pressable>(record).onTap, null);
      expect(find.text(noRecording), findsOneWidget);
    });
    testWidgets('Fits a low and narrow panel with large text', (t) async {
      await show(t, size: const Size(320, 420), textScale: 2);
      await open(t);
      await t.ensureVisible(base.pressable('Capture options'));
      await tap(t, 'Capture options');
      expect(t.takeException(), null);
      final card = t.getRect(menu),
          panel = t.getRect(find.byType(SidebarPanel));
      expect(panel.contains(card.topLeft), true);
      expect(panel.contains(card.bottomRight - const Offset(1, 1)), true);
    });
  });

  group('Leaving', () {
    testWidgets('Takes 180 ms, and only then may the screen be read', (
      t,
    ) async {
      await show(t);
      await open(t);
      bool? gone;
      unawaited(hidePanel(barrier: () async {}).then((v) => gone = v));
      await t.pump();
      expect(left(t), closeTo(16 / 3, 0.01));
      await t.pump(const Duration(milliseconds: 90));
      // Of cubic-bezier(0.4, 0, 1, 1), which starts slowly.
      expect(left(t), inExclusiveRange(16 / 3 - 0.5 * 460.0, 16 / 3));
      await t.pump(const Duration(milliseconds: 89));
      expect((find.byType(SidebarPanel).evaluate().length, gone), (1, null));
      await t.pump(const Duration(milliseconds: 2));
      await t.pump();
      expect(find.byType(SidebarPanel), findsNothing);
      await t.pump();
      await t.pump();
      expect(gone, true);
    });
    testWidgets('Is at once with reduced motion', (t) async {
      await show(t, still: true);
      await open(t);
      bool? gone;
      unawaited(hidePanel(barrier: () async {}).then((v) => gone = v));
      await t.pump();
      expect(find.byType(SidebarPanel), findsNothing);
      await t.pump();
      await t.pump();
      expect(gone, true);
    });
    testWidgets('That never ends is not taken for one that did', (t) async {
      await show(t);
      await open(t);
      final slide = Object();
      panelPresence.set(slide, shown: true);
      addTearDown(() => panelPresence.set(slide, shown: false));
      bool? gone;
      unawaited(hidePanel(barrier: () async {}).then((v) => gone = v));
      await t.pump(const Duration(milliseconds: 1900));
      expect(gone, null);
      await t.pump(const Duration(milliseconds: 200));
      expect(gone, false);
    });
    testWidgets('Waits for the real raster thread', (t) async {
      await show(t);
      await t.runAsync(rasterBarrier);
    });
    testWidgets('A press takes the panel away, then the picture', (t) async {
      final home = Directory.systemTemp.createTempSync('sidebar-shot');
      addTearDown(() => home.deleteSync(recursive: true));
      final world = CaptureWorld();
      final seen = <int>[];
      world
        ..leaves = (() => hidePanel(barrier: () async {}))
        ..write = (file) async {
          seen.add(find.byType(SidebarPanel).evaluate().length);
          file.writeAsBytesSync(pngBytes);
        };
      await show(
        t,
        capture: world,
        paths: RuntimePaths(environment: {'HOME': home.path}),
      );
      await open(t);
      await t.tap(base.pressable(main_));
      await t.pump();
      expect(base.pressable('Preparing capture…'), findsOneWidget);
      for (var i = 0; i < 60 && world.notices.isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(seen, [0]);
      expect(world.calls, [
        'clear',
        'hide',
        'shoot ${r.screenLayout(const Size(520, 960)).outputs.single.name}',
      ]);
      expect(world.notices.single.title, 'Screenshot saved');
    });
  });

  group('Page', () {
    testWidgets('Opens from the gear and from the preferences', (t) async {
      await show(t);
      await open(t);
      await tap(t, 'Capture settings');
      expect(find.byType(CaptureScreen), findsOneWidget);
      await tap(t, 'Back');
      expect(find.byType(CaptureScreen), findsNothing);
      await tap(t, 'Sidebar preferences');
      final row = find.text('Folder, default area and notification');
      await t.ensureVisible(row);
      await t.tap(row);
      await r.settle(t);
      expect(find.byType(CaptureScreen), findsOneWidget);
    });
    testWidgets('Saves each choice at once, and none by itself', (t) async {
      final c = await show(t, capture: CaptureWorld()..recorder = false);
      await open(t);
      await tap(t, 'Capture settings');
      expect(
        [
          screenshotArea.id,
          screenshotFolder.id,
          screenshotNotice.id,
        ].map((id) => saved(c, id)),
        [null, null, null],
      );
      await tap(t, 'Region');
      expect(saved(c, screenshotArea.id), 'region');
      final row = find.widgetWithText(SwitchRow, 'Show saved notification');
      await t.tap(row);
      await r.settle(t);
      expect(saved(c, screenshotNotice.id), false);
      expect(find.textContaining('clipboard'), findsNothing);
      await tap(t, 'Recording');
      expect(find.text(noRecording), findsOneWidget);
    });
    testWidgets('A path is typed only when the dialog does not open', (
      t,
    ) async {
      final home = Directory.systemTemp.createTempSync('sidebar-shot');
      addTearDown(() => home.deleteSync(recursive: true));
      final c = await show(
        t,
        paths: RuntimePaths(environment: {'HOME': home.path}),
      );
      await open(t);
      await tap(t, 'Capture settings');
      await load(t);
      expect(find.text('~/Pictures/Screenshots'), findsOneWidget);
      expect(find.text('Enter path'), findsNothing);
      final folder = find.byWidgetPredicate(
        (w) => w is Pressable && w.label.startsWith('Save screenshots to'),
      );
      await t.tap(folder);
      await load(t);
      expect(find.text('Could not open folder picker'), findsOneWidget);
      expect(base.pressable('Retry'), findsOneWidget);
      await tap(t, 'Enter path');
      await t.enterText(find.byType(EditableText).last, '${home.path}/gone');
      await t.tap(base.pressable('Save'));
      await load(t);
      expect(find.text('Folder unavailable'), findsOneWidget);
      expect(saved(c, screenshotFolder.id), null);
      await t.enterText(find.byType(EditableText).last, home.path);
      await t.tap(base.pressable('Save'));
      await load(t);
      expect(saved(c, screenshotFolder.id), home.path);
      expect(find.text('Could not open folder picker'), findsNothing);
      expect(find.text('Folder unavailable'), findsNothing);
      expect(t.takeException(), null);
    });
    testWidgets('An unforeseen place to be opened at is this page', (t) async {
      await show(t);
      sidebar.openCapture(1);
      await r.settle(t);
      expect(find.byType(CaptureScreen), findsOneWidget);
      expect(sidebar.atCapture, false);
      // While it is open too, and only once.
      sidebar.openCapture(1);
      await r.settle(t);
      await tap(t, 'Back');
      expect(find.byType(CaptureScreen), findsNothing);
      sidebar.openCapture(1);
      await r.settle(t);
      expect(find.byType(CaptureScreen), findsOneWidget);
    });
  });

  group('Captures', () {
    for (final (name, size, dark, text) in [
      ('menu-dark-960', const Size(520, 960), true, 1.0),
      ('menu-light-600', const Size(520, 600), false, 1.0),
      ('menu-dark-large-text', const Size(520, 720), true, 1.6),
      ('page-dark', const Size(520, 960), true, 1.0),
      ('page-light-problem', const Size(520, 720), false, 1.0),
      ('page-light-600-large-text', const Size(520, 600), false, 1.6),
    ]) {
      testWidgets(name, (t) async {
        final home = Directory.systemTemp.createTempSync('sidebar-capture');
        addTearDown(() => home.deleteSync(recursive: true));
        await t.runAsync(
          () => writePicture('${home.path}/banner.png', Colors.teal),
        );
        final c = await show(
          t,
          size: size,
          dark: dark,
          textScale: text,
          capture: CaptureWorld()..recorder = false,
          paths: RuntimePaths(environment: const {'HOME': '/home/someone'}),
          filled: true,
        );
        save(c, banner.id, '${home.path}/banner.png');
        save(c, profileName.id, 'Test person');
        if (name.contains('problem')) {
          save(
            c,
            screenshotFolder.id,
            '/home/someone/A folder with a long name/and another one/that needs'
            ' two lines and still does not fit in them/Screenshots',
          );
        }
        await open(t);
        await load(t);
        if (name.startsWith('menu')) {
          await tap(t, 'Capture options');
        } else {
          await tap(t, 'Capture settings');
          if (name.contains('problem')) {
            await t.tap(
              find.byWidgetPredicate(
                (w) => w is Pressable && w.label.startsWith('Save screenshots'),
              ),
            );
            await load(t);
            await t.runAsync(
              () => c.read(captureProvider.notifier).saveFolder('/nonexistent'),
            );
          }
        }
        await load(t);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/capture/$name.png'),
        );
        expect(t.takeException(), null);
      });
    }
  });
}
