// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/settings.dart';
import 'package:licorice_nook_bar/dashboard_hover.dart';
import 'package:licorice_nook_bar/dashboard_offer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'edge_test.dart' as edge;
import 'first_page_test.dart' as page;
import 'page_test.dart' as screen;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

void main() {
  setUpAll(base.loadReviewFonts);

  testWidgets('Offered only after a conflict, with Undo and Dismiss', (
    t,
  ) async {
    final store = edge.MemoryStore(edge.withDashboard(edge.custom));
    // The first run turns the dashboard's hover off.
    await edge.session(t, store);
    final c = edge.started(store);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: DashboardOffer())),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    final off = base.pressable('Turn off dashboard edge');
    expect(off, findsNothing, reason: 'no conflict');

    // The person turns it on again in Denial Settings.
    restoreDashboardHover(
      c.read(shellSettingsProvider),
      c.read(shellSettingsProvider.notifier),
    );
    await t.pump(const Duration(milliseconds: 400));
    bool hover() => dashboardHoverEnabled(c.read(shellSettingsProvider));
    expect(off, findsOneWidget);
    expect(hover(), true, reason: 'offered, never taken');

    await t.tap(off);
    await t.pump();
    expect(hover(), false);
    await t.tap(base.pressable('Undo'));
    await t.pump();
    expect(hover(), true);

    await t.tap(base.pressable('Dismiss'));
    await t.pump(const Duration(milliseconds: 400));
    expect(off, findsNothing);
    expect(hover(), true);
    c.dispose();
  });

  for (final (scale, height) in [
    (1.0, 720.0),
    (1.0, 960.0),
    (1.6, 960.0),
    (2.0, 960.0),
    (2.0, 1440.0),
  ]) {
    testWidgets('It fits the panel at $scale on $height', (t) async {
      final c = await page.show(
        t,
        size: Size(520, height),
        textScale: scale,
        filled: true,
      );
      final settings = c.read(shellSettingsProvider.notifier);
      turnOffDashboardHover(c.read(shellSettingsProvider), settings);
      restoreDashboardHover(c.read(shellSettingsProvider), settings);
      await screen.open(t);
      await t.pump(const Duration(milliseconds: 400));
      await r.settle(t);
      expect(t.takeException(), isNull);
      final off = base.pressable('Turn off dashboard edge');
      if (off.evaluate().isEmpty) {
        expect(height / scale, lessThan(900), reason: 'there is no room');
        expect(base.pressable('Dismiss'), findsNothing);
        return;
      }
      await t.tap(off);
      await r.settle(t);
      expect(base.pressable('Undo').hitTestable(), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect(base.pressable('Undo'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
