// SPDX-License-Identifier: GPL-3.0-only
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'first_page_test.dart' show show;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;
import 'page_test.dart' show Sound, starts, open, notes;

void main() {
  setUpAll(base.loadReviewFonts);
  testWidgets('A message dismissed just before closing is dismissed once', (
    t,
  ) async {
    final c = await show(t, filled: true);
    await open(t);
    await t.tap(starts('Download finished'), buttons: kMiddleMouseButton);
    await t.pump(const Duration(milliseconds: 50));
    sidebar.close();
    for (var i = 0; i < 6; i++) {
      await r.settle(t);
    }
    await open(t);
    expect(notes(c).calls, ['dismiss 2']);
  });
  testWidgets('A dismissed message is dismissed once', (t) async {
    final c = await show(t, filled: true);
    await open(t);
    await t.tap(starts('Download finished'), buttons: kMiddleMouseButton);
    for (var i = 0; i < 6; i++) {
      await r.settle(t);
    }
    expect(notes(c).calls, ['dismiss 2']);
  });
  testWidgets('Closing under a drag still saves the volume', (t) async {
    final s = Sound();
    await show(t, services: s, filled: true);
    await open(t);
    final f = find.byType(LevelSlider).at(1);
    final hand = await t.startGesture(t.getCenter(f));
    await hand.moveBy(const Offset(30, 0));
    await hand.moveBy(const Offset(30, 0));
    await t.pump();
    sidebar.close();
    for (var i = 0; i < 4; i++) {
      await r.settle(t);
    }
    await hand.up();
    await r.settle(t);
    expect(s.calls.last, startsWith('commit'));
  });
  testWidgets('A slider that loses its value in a drag ends the drag', (
    t,
  ) async {
    final log = <String>[];
    double? v = .5;
    late StateSetter set;
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (_, s) {
              set = s;
              return Center(
                child: SizedBox(
                  width: 300,
                  child: LevelSlider(
                    label: 'x',
                    value: v,
                    icon: Icons.add,
                    onChanged: v == null ? null : (x) => log.add('set'),
                    onStart: () => log.add('start'),
                    onCommit: (_) => log.add('commit'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    final hand = await t.startGesture(t.getCenter(find.byType(LevelSlider)));
    await hand.moveBy(const Offset(30, 0));
    await hand.moveBy(const Offset(30, 0));
    await t.pump();
    set(() => v = null);
    await t.pump();
    await hand.up();
    await t.pump();
    set(() => v = .1);
    await t.pump();
    expect(find.byType(CompositedTransformFollower), findsNothing);
    expect(log.last, 'commit');
  });
  testWidgets('New message during group exit survives', (t) async {
    final c = await show(
      t,
      messages: [message(21, app: 'Synthetic app', group: 'same')],
    );
    await open(t);
    await t.tap(starts('Message 21'), buttons: kMiddleMouseButton);
    await t.pump(const Duration(milliseconds: 50));
    notes(c).show([
      message(22, app: 'Synthetic app', group: 'same'),
      message(21, app: 'Synthetic app', group: 'same'),
    ]);
    for (var i = 0; i < 5; i++) {
      await r.settle(t);
    }
    expect(notes(c).calls, ['dismiss 21']);
    expect(starts('Message 22'), findsOneWidget);
  });
  testWidgets('External removal during drag does not dismiss the replacement', (
    t,
  ) async {
    final c = await show(t, messages: [message(21, app: 'Synthetic app')]);
    await open(t);
    final hand = await t.startGesture(t.getCenter(starts('Message 21')));
    await hand.moveBy(const Offset(100, 0));
    await t.pump();
    notes(c).show([message(22, app: 'New app')]);
    await t.pump();
    await hand.up();
    for (var i = 0; i < 5; i++) {
      await r.settle(t);
    }
    expect(notes(c).calls, isEmpty);
    expect(starts('Message 22'), findsOneWidget);
    expect(t.takeException(), null);
  });
  testWidgets('Device change finishes the old slider gesture exactly once', (
    t,
  ) async {
    final log = <String>[];
    String device = 'a';
    late StateSetter set;
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (_, s) {
              set = s;
              final current = device;
              return Center(
                child: SizedBox(
                  width: 300,
                  child: LevelSlider(
                    label: 'device',
                    interactionKey: current,
                    value: .5,
                    icon: Icons.add,
                    onChanged: (_) => log.add('set $current'),
                    onCommit: (_) => log.add('commit $current'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    final hand = await t.startGesture(t.getCenter(find.byType(LevelSlider)));
    await hand.moveBy(const Offset(60, 0));
    await t.pump();
    set(() => device = 'b');
    await t.pump();
    final secondFinger = TestGesture(
      dispatcher: t.sendEventToBinding,
      pointer: 10007,
      device: 10007,
    );
    await secondFinger.down(t.getCenter(find.byType(LevelSlider)));
    await hand.moveBy(const Offset(35, 0));
    await t.pump();
    await secondFinger.up();
    await hand.up();
    await t.pump();
    expect(log.where((line) => line.endsWith('b')), isEmpty);
    expect(log.where((line) => line == 'commit a'), hasLength(1));
    await t.drag(find.byType(LevelSlider), const Offset(-40, 0));
    await t.pump();
    expect(log.where((line) => line == 'commit b'), hasLength(1));
    expect(find.byType(CompositedTransformFollower), findsNothing);
  });
}
