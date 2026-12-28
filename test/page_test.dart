// SPDX-License-Identifier: GPL-3.0-only
/// The sliders, buttons, notifications and footer of the first page, used
/// through the whole panel.
library;

import 'dart:ui' show Tristate;

import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/footer.dart';
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/notifications.dart';
import 'package:licorice_nook_bar/page_layout.dart';
import 'package:licorice_nook_bar/panel.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:licorice_nook_bar/tasks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'first_page_test.dart' show load, save, saved, show;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

final silentNow = Provider<bool>((_) => false);

/// Writes down what the page asks of the sound.
class Sound extends r.Services {
  final calls = <String>[];
  @override
  get muted => silentNow;
  @override
  void beginVolumeInteraction() => calls.add('begin');
  @override
  void setVolume(double v) => calls.add('set ${(v * 100).round()}');
  @override
  void commitVolume(double v) => calls.add('commit ${(v * 100).round()}');
  @override
  void setMuted(bool v) => calls.add('muted $v');
}

Finder slider(String label) =>
    find.byWidgetPredicate((w) => w is LevelSlider && w.label == label);

/// The button whose label starts with [label].
Finder starts(String label) =>
    find.byWidgetPredicate((w) => w is Pressable && w.label.startsWith(label));

Future<void> open(WidgetTester t) async {
  sidebar.open(1);
  await r.settle(t);
  await r.settle(t);
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(base.pressable(label));
  await r.settle(t);
  await r.settle(t);
}

FakeNotifications notes(ProviderContainer c) =>
    c.read(desktopNotificationsProvider.notifier) as FakeNotifications;

void main() {
  setUpAll(base.loadReviewFonts);

  group('Heights', () {
    PageLayout at(double height, {bool footer = false, double player = 120}) =>
        PageLayout.of(
          height,
          PageParts(
            profile: 48,
            sliders: 124,
            buttons: 176,
            listMinimum: 114,
            summary: 44,
            player: player,
            footer: footer ? 244 : 44,
            footerOpen: footer,
          ),
        );
    test('Room goes to the list, then the banner, then scrolls', () {
      for (final (height, list, banner) in [
        (904.0, true, 84.0),
        (750.0, true, 84.0),
        (749.0, true, 48.0),
        (714.0, true, 48.0),
        (713.0, false, 84.0),
        (644.0, false, 48.0),
      ]) {
        final page = at(height);
        expect((page.list, page.banner), (list, banner), reason: '$height');
        expect(page.top, page.banner + 48 + 124 + 176 + 2 * cardGap);
      }
      expect(at(643).top, lessThan(48 + 48 + 124 + 176 + 2 * cardGap));
    });
    test('The cards and their gaps always fill the height', () {
      for (var height = 500.0; height < 1300; height += 7) {
        for (final footer in [false, true]) {
          for (final player in [44.0, 120.0, 276.0]) {
            final page = at(height, footer: footer, player: player);
            final used =
                page.top +
                page.notifications +
                player +
                page.footer +
                3 * cardGap;
            expect(used, lessThanOrEqualTo(height + 0.01));
            if (page.list) expect(used, closeTo(height, 0.01));
            if (footer) expect(page.list, false);
          }
        }
      }
    });
    test('Half way, the heights still add up', () {
      final from = at(1000), to = at(1000, footer: true);
      double sum(PageLayout p) =>
          p.top + p.notifications + p.footer + 120 + 3 * cardGap;
      final middle = PageLayout.lerp(from, to, 0.5);
      expect(sum(middle), closeTo((sum(from) + sum(to)) / 2, 0.01));
    });
  });

  group('Sliders', () {
    testWidgets('A press, a drag, the wheel and the keys', (t) async {
      final sound = Sound();
      await show(t, services: sound);
      await open(t);
      final box = t.getRect(slider('Volume'));

      await t.tapAt(box.centerRight - const Offset(2, 0));
      await r.settle(t);
      expect(sound.calls, ['begin', 'set 100', 'commit 100']);
      sound.calls.clear();

      final hand = await t.startGesture(box.center);
      await hand.moveBy(const Offset(60, 0));
      await t.pump();
      expect(find.textContaining('%'), findsOneWidget);
      await hand.moveTo(box.centerLeft);
      await hand.up();
      await r.settle(t);
      expect(sound.calls.first, 'begin');
      expect(sound.calls.where((c) => c == 'begin').length, 1);
      expect(sound.calls.where((c) => c.startsWith('commit')).toList(), [
        'commit 0',
      ]);
      expect(find.textContaining('%'), findsNothing);
      sound.calls.clear();

      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      mouse.hover(box.center);
      await t.sendEventToBinding(mouse.scroll(const Offset(0, -20)));
      await t.pump();
      expect(sound.calls, ['begin', 'set 70', 'commit 70']);
      sound.calls.clear();

      Focus.of(
        t.element(
          find
              .descendant(
                of: slider('Volume'),
                matching: find.byType(GestureDetector),
              )
              .first,
        ),
      ).requestFocus();
      await t.pump();
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.pageUp,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
      ]) {
        await t.sendKeyEvent(key);
      }
      expect(sound.calls.where((c) => c.startsWith('set')), [
        'set 70',
        'set 60',
        'set 75',
        'set 0',
        'set 100',
      ]);
    });

    testWidgets('Moving a muted volume turns the sound on', (t) async {
      final services = _Muted();
      await show(t, services: services);
      await open(t);
      await t.tapAt(t.getCenter(slider('Volume')));
      expect(services.calls.take(2), ['begin', 'muted false']);
    });

    testWidgets('A level that is not there says why and does nothing', (
      t,
    ) async {
      final sound = _Absent();
      await show(t, services: sound);
      await open(t);
      await t.tapAt(t.getCenter(slider('Volume')));
      await t.drag(slider('Volume'), const Offset(80, 0));
      expect(sound.calls, isEmpty);
      final node = t.getSemantics(find.bySemanticsLabel('Volume'));
      expect(node.value, 'No sound output');
      expect(node.flagsCollection.isEnabled, Tristate.isFalse);
    });
  });

  group('Buttons', () {
    testWidgets('Each one does its thing', (t) async {
      final sound = Sound();
      final c = await show(t, services: sound, filled: true);
      await open(t);
      final net = c.read(networkConnectivityProvider.notifier) as FakeNetwork;
      final radio = c.read(bluetoothProvider.notifier) as FakeBluetooth;
      final plane = c.read(airplaneModeProvider.notifier) as FakeAirplane;

      expect(base.pressable('Wi-Fi, Test network'), findsOneWidget);
      expect(base.pressable('Bluetooth, Test headphones'), findsOneWidget);
      await tap(t, 'Turn Wi-Fi off');
      expect(net.calls, ['radio false']);
      await tap(t, 'Turn Bluetooth off');
      expect(radio.calls, ['power false']);
      await tap(t, 'Do not disturb, off');
      expect(base.pressable('Do not disturb, on'), findsOneWidget);
      await tap(t, 'Sound, on');
      expect(sound.calls, ['muted true']);
      await tap(t, 'Airplane mode, off');
      expect(plane.calls, [true]);
      expect(base.pressable('Airplane mode, on'), findsOneWidget);
      expect(find.byType(ScreenOverlay), findsNothing);
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('The arrows and the names open the right screen', (t) async {
      await show(t, filled: true);
      await open(t);
      for (final (label, title) in [
        ('Wi-Fi, Test network', 'Wi-Fi'),
        ('Bluetooth, Test headphones', 'Bluetooth'),
        ('Sound options', 'Output'),
        ('Microphone options', 'Input'),
        ('Power profile options', 'Power profile'),
      ]) {
        await tap(t, label);
        expect(
          find.descendant(
            of: find.byType(ScreenOverlay),
            matching: find.text(title),
          ),
          findsWidgets,
          reason: label,
        );
        await tap(t, 'Done');
        expect(find.byType(ScreenOverlay), findsNothing);
      }
    });

    testWidgets('The power profile goes round what the computer offers', (
      t,
    ) async {
      final c = await show(t);
      await open(t);
      final power = c.read(desktopPowerModesProvider.notifier) as FakePower;
      await t.tap(starts('Power profile, Balanced'));
      await r.settle(t);
      expect(power.calls, [PowerProfile.performance]);
      await t.tap(starts('Power profile, Performance'));
      await r.settle(t);
      expect(power.calls.last, PowerProfile.powerSave);
    });

    testWidgets('A mouse that rests on a button names it', (t) async {
      await show(t);
      await open(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(starts('Airplane mode')));
      await r.settle(t);
      expect(find.text('Airplane mode, off'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await r.settle(t);
      await r.settle(t);
      expect(find.text('Airplane mode, off'), findsNothing);
    });
  });

  group('Notifications', () {
    Finder card(String title) => starts(title);

    testWidgets('Dragged far enough it leaves, less and it comes back', (
      t,
    ) async {
      final c = await show(t, filled: true);
      await open(t);
      final home = t.getRect(card('Download finished'));

      await t.drag(card('Download finished'), const Offset(60, 0));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(card('Download finished')).left, greaterThan(home.left));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(t.getRect(card('Download finished')), home);
      expect(notes(c).calls, isEmpty);

      await t.drag(card('Download finished'), const Offset(-140, 0));
      await t.pump();
      expect(notes(c).calls, isEmpty, reason: 'told only once it has left');
      for (var i = 0; i < 5; i++) {
        await r.settle(t);
      }
      expect(notes(c).calls, ['dismiss 2']);
      expect(card('Download finished'), findsNothing);
    });

    testWidgets('Its neighbours follow a little', (t) async {
      await show(t, filled: true);
      await open(t);
      final before = t.getRect(starts('Test chat')).left;
      final hand = await t.startGesture(t.getCenter(card('Download finished')));
      await hand.moveBy(const Offset(20, 0));
      await hand.moveBy(const Offset(50, 0));
      await t.pump();
      final by = t.getRect(card('Download finished')).left - before;
      expect(by, greaterThan(40));
      expect(
        t.getRect(starts('Test chat')).left - before,
        closeTo(by * 0.3, 0.1),
      );
      await hand.cancel();
      await r.settle(t);
      await r.settle(t);
      expect(t.getRect(card('Download finished')).left, before);
    });

    testWidgets('One the app keeps does not leave', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      final one = card('Updates are being installed');
      final home = t.getRect(one).left;
      final hand = await t.startGesture(t.getCenter(one));
      await hand.moveBy(const Offset(20, 0));
      await hand.moveBy(const Offset(200, 0));
      await t.pump();
      expect(t.getRect(one).left - home, closeTo(24, 1e-9));
      await hand.up();
      await r.settle(t);
      await r.settle(t);
      expect(t.getRect(one).left, home);
      await t.tap(one, buttons: kMiddleMouseButton);
      await r.settle(t);
      await r.settle(t);
      expect(notes(c).calls, isEmpty);
    });

    testWidgets('A drag up or down scrolls, it does not dismiss', (t) async {
      final c = await show(
        t,
        messages: [for (var i = 1; i < 12; i++) message(i, app: 'App $i')],
      );
      await open(t);
      await t.drag(card('Message 1,'), const Offset(30, -90));
      await r.settle(t);
      expect(card('Message 1,').hitTestable(), findsNothing);
      expect(notes(c).calls, isEmpty);
    });

    testWidgets('The middle button and Delete dismiss; focus moves on', (
      t,
    ) async {
      final c = await show(t, filled: true);
      await open(t);
      await t.tap(card('Download finished'), buttons: kMiddleMouseButton);
      for (var i = 0; i < 4; i++) {
        await r.settle(t);
      }
      expect(notes(c).calls, ['dismiss 2']);
      final node = t.widget<Pressable>(starts('Test chat')).focusNode!;
      node.requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      expect(t.widget<Pressable>(card('Updates')).focusNode!.hasFocus, true);
      for (var i = 0; i < 4; i++) {
        await r.settle(t);
      }
      expect(notes(c).calls, containsAll(['dismiss 4', 'dismiss 3']));
    });

    testWidgets('Opened, it has its actions, and says when one fails', (
      t,
    ) async {
      final c = await show(t, filled: true);
      await open(t);
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      await t.tap(starts('Test chat'));
      await r.settle(t);
      await r.settle(t);
      expect(find.text('Reply'), findsOneWidget);
      await t.tap(find.text('Copy').first);
      await t.pump();
      expect(copied, ['Invented friend\nAre we still meeting at six?']);
      expect(find.text('Copied'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(find.text('Copied'), findsNothing);
      notes(c).works = false;
      await t.tap(find.text('Reply'));
      await r.settle(t);
      expect(notes(c).calls, ['action 4 reply']);
      expect(find.text('Notification action unavailable.'), findsOneWidget);
      await tap(t, 'Close message');
      expect(find.text('Notification action unavailable.'), findsNothing);
    });

    testWidgets('A refused dismissal puts it back and says so', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      notes(c).works = false;
      await t.tap(card('Download finished'), buttons: kMiddleMouseButton);
      for (var i = 0; i < 4; i++) {
        await r.settle(t);
      }
      expect(card('Download finished').hitTestable(), findsOneWidget);
      expect(find.text('Notification could not be dismissed.'), findsOneWidget);
    });

    testWidgets('Clear all keeps what the app keeps', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      await tap(t, 'Clear all');
      expect(notes(c).calls, ['clear all']);
      expect(find.text('1 notification'), findsOneWidget);
      expect(t.widget<Pressable>(base.pressable('Clear all')).onTap, null);
    });

    testWidgets('With little room there is a line that opens the screen', (
      t,
    ) async {
      final c = await show(t, size: const Size(520, 600), filled: true);
      await open(t);
      expect(find.byType(NotificationList), findsNothing);
      await tap(t, '4 notifications, show them');
      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(card('Download finished').hitTestable(), findsOneWidget);
      notes(c).show(const []);
      await r.settle(t);
      expect(find.text('Nothing here'), findsOneWidget);
      await tap(t, 'Done');
      expect(find.text('No notifications'), findsOneWidget);
      expect(base.pressable('No notifications, show them'), findsNothing);
    });
  });

  group('Footer', () {
    final noon = DateTime(2030, 1, 1, 12);

    testWidgets('Opens without moving off the screen, and closes', (t) async {
      await show(t, filled: true);
      await open(t);
      expect(find.byType(NotificationList), findsOneWidget);
      await t.tap(starts('Tuesday, January 1'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 70));
        expect(t.takeException(), null);
      }
      expect(find.byType(NotificationList), findsNothing);
      expect(find.text('January 2030'), findsOneWidget);
      final panel = t.getRect(find.byType(SidebarPanel));
      final footer = t.getRect(find.byType(SidebarFooter));
      expect(footer.height, 244);
      expect(footer.bottom, panel.bottom - 10);
      await tap(t, 'Close calendar, tasks and timer');
      expect(find.byType(NotificationList), findsOneWidget);
    });

    testWidgets('The calendar turns its pages and comes back', (t) async {
      await show(t, filled: true);
      await open(t);
      await t.tap(starts('Tuesday, January 1'));
      await r.settle(t);
      await r.settle(t);
      await t.tap(starts('Previous month'));
      await r.settle(t);
      expect(find.text('December 2029'), findsOneWidget);
      await t.tap(starts('Next month'));
      await t.tap(starts('Next month'));
      await r.settle(t);
      expect(find.text('February 2030'), findsOneWidget);
      await t.tap(starts('February 2030'));
      await r.settle(t);
      expect(find.text('January 2030'), findsOneWidget);
    });

    test('Weeks start where the user lives; every month is whole', () {
      expect(firstWeekday(const Locale('pt', 'BR')), DateTime.sunday);
      expect(firstWeekday(const Locale('en', 'US')), DateTime.sunday);
      expect(firstWeekday(const Locale('de', 'DE')), DateTime.monday);
      expect(firstWeekday(const Locale('ar', 'EG')), DateTime.saturday);
      for (final start in [
        DateTime.sunday,
        DateTime.monday,
        DateTime.saturday,
      ]) {
        for (var m = 0; m < 48; m++) {
          final month = DateTime(2028, 1 + m);
          final days = calendarDays(month, start);
          expect(days.first.weekday, start);
          expect(days.length % 7, 0);
          expect(
            days.where((d) => d.month == month.month).length,
            DateTime(month.year, month.month + 1, 0).day,
          );
          for (var i = 1; i < days.length; i++) {
            expect(
              DateTime.utc(days[i].year, days[i].month, days[i].day)
                  .difference(
                    DateTime.utc(
                      days[i - 1].year,
                      days[i - 1].month,
                      days[i - 1].day,
                    ),
                  )
                  .inDays,
              1,
            );
          }
        }
      }
    });

    testWidgets('A task is added, done, deleted and brought back', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      await t.tap(starts('Tuesday, January 1'));
      await r.settle(t);
      await tap(t, 'Tasks');
      expect(find.text('No tasks'), findsOneWidget);
      await tap(t, 'Add task');
      await t.enterText(find.byType(EditableText), '  Water the plants ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await r.settle(t);
      List<(String, bool)> kept() => [
        for (final task in parseTasks(saved(c, tasksOption.id)! as String))
          (task.text, task.done),
      ];
      expect(kept(), [('Water the plants', false)]);
      await t.tap(starts('Water the plants'));
      await r.settle(t);
      expect(find.text('No tasks'), findsOneWidget);
      expect(kept(), [('Water the plants', true)]);
      await tap(t, 'Done');
      await tap(t, 'Delete Water the plants');
      expect(kept(), isEmpty);
      expect(find.text('Nothing done yet'), findsOneWidget);
      await tap(t, 'Undo');
      expect(kept(), [('Water the plants', true)]);
      await tap(t, 'Delete Water the plants');
      await t.pump(const Duration(seconds: 6));
      expect(base.pressable('Undo'), findsNothing);
      await tap(t, 'Close calendar, tasks and timer');
    });

    testWidgets('Escape leaves the new task, not the panel', (t) async {
      await show(t, filled: true);
      await open(t);
      await t.tap(starts('Tuesday, January 1'));
      await r.settle(t);
      await tap(t, 'Tasks');
      await tap(t, 'Add task');
      await t.enterText(find.byType(EditableText), 'Half a thought');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      expect(find.byType(EditableText), findsNothing);
      expect(sidebar.opened, true);
      expect(find.text('No tasks'), findsOneWidget);
    });

    test('Saved tasks that are damaged do not break the page', () {
      expect(parseTasks(''), isEmpty);
      expect(parseTasks('not json'), isEmpty);
      expect(parseTasks('{"text":"x"}'), isEmpty);
      expect(
        parseTasks(
          '[1,null,{"text":"kept","done":true},{"done":true},{"text":7}]',
        ).map((t) => (t.text, t.done)),
        [('kept', true)],
      );
    });

    testWidgets('The timer runs on the clock, also with the panel closed', (
      t,
    ) async {
      var now = noon;
      await show(t, filled: true, clock: () => now);
      await open(t);
      await t.tap(starts('Tuesday, January 1'));
      await r.settle(t);
      await tap(t, 'Timer');
      expect(find.text('25:00'), findsOneWidget);
      await tap(t, 'Start');
      now = noon.add(const Duration(minutes: 5, milliseconds: 500));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('20:00'), findsOneWidget);
      sidebar.close();
      await r.settle(t);
      await r.settle(t);
      expect(find.byType(SidebarPanel), findsNothing);
      now = noon.add(const Duration(minutes: 30));
      await open(t);
      await t.tap(starts('Tuesday, January 1'));
      await r.settle(t);
      await tap(t, 'Timer');
      expect(find.text('Time is up'), findsOneWidget);
      await tap(t, 'Reset');
      expect(find.text('25:00'), findsOneWidget);
      await tap(t, 'Stopwatch');
      await tap(t, 'Start');
      now = now.add(const Duration(seconds: 65));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('01:05'), findsOneWidget);
      await tap(t, 'Pause');
      now = now.add(const Duration(hours: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('01:05'), findsOneWidget);
    });
  });

  group('Connections', () {
    testWidgets('A new network asks for its password, once', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      final net = c.read(networkConnectivityProvider.notifier) as FakeNetwork;
      await tap(t, 'Wi-Fi, Test network');
      net.calls.clear();
      await t.tap(starts('Neighbour'));
      await r.settle(t);
      await r.settle(t);
      await t.enterText(find.byType(EditableText), 'invented-secret');
      await t.pump();
      expect(
        t.widget<EditableText>(find.byType(EditableText)).obscureText,
        true,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await r.settle(t);
      expect(net.calls, ['connect Neighbour invented-secret']);
      net.show(
        c
            .read(networkConnectivityProvider)
            .copyWith(error: 'Incorrect network password'),
      );
      await r.settle(t);
      expect(find.textContaining('assword'), findsWidgets);
      expect(find.textContaining('invented-secret'), findsNothing);
    });

    testWidgets('Pairing shows the code and sends the answer', (t) async {
      final c = await show(t, filled: true);
      await open(t);
      final radio = c.read(bluetoothProvider.notifier) as FakeBluetooth;
      await tap(t, 'Bluetooth, Test headphones');
      radio.show(
        bluetooth(
          pairing: const BluetoothPairingRequest(
            id: 1,
            kind: BluetoothPairingRequestKind.confirmation,
            devicePath: '/synthetic/new',
            address: '00:00:00:00:00:02',
            deviceName: 'New speaker',
            passkey: 1234,
          ),
        ),
      );
      await r.settle(t);
      expect(find.text('Pair with New speaker?'), findsOneWidget);
      expect(find.textContaining('001234'), findsOneWidget);
      radio.calls.clear();
      await tap(t, 'Confirm pairing');
      expect(radio.calls, ['answer true -']);
    });
  });

  group('Captures', () {
    for (final (name, size, dark, text, steps) in [
      ('footer-calendar', 960.0, true, 1.0, ['Tuesday']),
      ('footer-tasks', 720.0, false, 1.0, ['Tuesday', 'Tasks']),
      ('footer-timer', 600.0, true, 1.0, ['Tuesday', 'Timer', 'Start']),
      ('footer-large-text', 960.0, false, 1.6, ['Tuesday', 'Tasks']),
      ('notification-open', 960.0, false, 1.0, ['Test chat']),
      ('notifications', 600.0, true, 1.0, ['4 notifications']),
      ('wifi', 960.0, true, 1.0, ['Wi-Fi, ', 'Neighbour']),
      ('bluetooth', 720.0, false, 1.0, ['Bluetooth, ']),
      ('output', 720.0, true, 1.0, ['Sound options']),
      ('power-profile', 600.0, false, 1.0, ['Power profile options']),
    ]) {
      testWidgets(name, (t) async {
        final c = await show(
          t,
          size: Size(520, size),
          dark: dark,
          textScale: text,
          filled: true,
          populated: true,
        );
        save(
          c,
          tasksOption.id,
          encodeTasks(const [
            Task('Water the plants'),
            Task('Write to an invented friend'),
            Task('Buy bread', done: true),
          ]),
        );
        await open(t);
        for (final step in steps) {
          await t.ensureVisible(starts(step).first);
          await r.settle(t);
          await t.tap(starts(step).first);
          await r.settle(t);
          await r.settle(t);
        }
        await load(t);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/page-$name.png'),
        );
        expect(t.takeException(), null);
      });
    }
  });
}

final mutedNow = Provider<bool>((_) => true);
final absent = Provider<bool>((_) => false);

class _Muted extends Sound {
  @override
  get muted => mutedNow;
}

class _Absent extends Sound {
  @override
  get volumeAvailable => absent;
}
