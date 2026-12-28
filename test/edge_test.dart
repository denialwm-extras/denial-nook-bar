// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:licorice_nook_bar/dashboard_hover.dart';
import 'package:licorice_nook_bar/denial_profile.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/edge_strip.dart';
import 'package:licorice_nook_bar/shortcut_offer.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const surface = SidebarEdgeSurface();

/// Two 400x900 outputs side by side, with the strip and the panel on each.
class Scene {
  Scene(this.t, this.c);
  final WidgetTester t;
  final ProviderContainer c;
  final events = {
    for (final id in [1, 2])
      id: StreamController<ShellSurfaceEnvironment>.broadcast(sync: true),
  };

  Future<void> show() async {
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(() {
      for (final e in events.values) {
        e.close();
      }
    });
    ShellSurfaceContext context(int id) => ShellSurfaceContext(
      environment: r.environment(id),
      events: events[id]!.stream,
      services: r.Services(),
    );
    await t.pumpWidget(
      r.app(
        c,
        Stack(
          children: [
            for (final id in [1, 2]) ...[
              Positioned.fromRect(
                rect: Rect.fromLTWH((id - 1) * 400.0, 0, 400, 900),
                child: SidebarView(surface: context(id)),
              ),
              Positioned.fromRect(
                rect: surface.place(r.environment(id))!.bounds,
                child: SidebarEdgeView(surface: context(id)),
              ),
            ],
          ],
        ),
        size: const Size(800, 900),
      ),
    );
    await t.pump();
    // Longer than the settle time, so the strips are ready.
    await t.pump(const Duration(milliseconds: 500));
  }

  List<Rect> get regions =>
      c.read(shellInteractionRegistryProvider).childRegionsAboveWindows;

  Future<TestGesture> mouse(Offset at) async {
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(g.removePointer);
    await g.addPointer(location: at);
    await t.pump();
    return g;
  }

  void option(String id, Object value) =>
      c.read(shellSettingsProvider.notifier).setPluginOption(id, value);

  Future<void> finish() async {
    sidebar.close();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }
}

const inside = Offset(200, 450);
const edge1 = Offset(4, 450);
const edge2 = Offset(404, 450);
const past = Duration(milliseconds: 200);

ShellSurfaceEnvironment environment({
  bool overview = false,
  bool fullscreen = false,
}) => ShellSurfaceEnvironment(
  output: r.layout([1]).outputs.single,
  workArea: const Rect.fromLTWH(0, 0, 400, 900),
  isMainOutput: true,
  workspaceId: 1,
  fullscreen: fullscreen,
  overview: overview,
  desktopVisible: false,
  wallpaperSelectorVisible: false,
  locked: false,
  settings: const ShellSettings(),
  defaultOutputSelected: true,
);

/// A settings file in memory, so the real controller's load, debounce and
/// write run. A second container on the same store is a restart.
class MemoryStore implements SettingsStore {
  MemoryStore(this.saved);
  ShellSettings saved;
  Completer<void>? gate;
  bool failRead = false;
  final writes = <ShellSettings>[];
  @override
  Future<ShellSettings?> read() async {
    await gate?.future;
    if (failRead) throw StateError('Synthetic read failure');
    return ShellSettings.fromJson(saved.toJson());
  }

  @override
  Future<void> write(ShellSettings settings) async {
    writes.add(settings);
    saved = settings;
  }
}

ProviderContainer started(MemoryStore store) => ProviderContainer(
  overrides: [
    ...base.contain(),
    settingsStoreProvider.overrideWithValue(store),
    displayLayoutProvider.overrideWith(r.Layout.new),
    denialProfileProvider.overrideWith((_) => base.profile()),
    userAppWindowsProvider.overrideWith((ref) => ref.watch(r.windows)),
  ],
);

const custom = ShellPopupPlacement(
  anchor: ShellPopupAnchor.topLeft,
  width: 512,
  height: 633,
  margin: 17,
);
ShellSettings withDashboard(ShellPopupPlacement placement) => ShellSettings(
  overlays: const ShellOverlaySettings().withPlacement(
    ShellOverlaySurface.dashboard,
    placement,
  ),
);

/// Mounts the strips on a fresh container, then shuts it down.
Future<void> session(
  WidgetTester t,
  MemoryStore store, [
  FutureOr<void> Function(ProviderContainer c)? body,
]) async {
  final c = started(store);
  final scene = Scene(t, c);
  await scene.show();
  await body?.call(c);
  await t.pump(const Duration(milliseconds: 400));
  await scene.finish();
  c.dispose();
}

void main() {
  setUpAll(base.loadReviewFonts);
  tearDown(() => sidebar.close());

  test('Strip bounds: left edge, centered, whole pixels at every scale', () {
    for (final scale in [1.0, 1.5, 2.0]) {
      final output = Rect.fromLTWH(100, 0, 3440 / scale, 1440 / scale);
      final area = Rect.fromLTRB(0, 33, output.width, output.height);
      final b = edgeStripBounds(area: area, scale: scale);
      expect(b.left, 0);
      expect(b.width, closeTo(edgeStripWidth, 0.5 / scale + 1e-9));
      expect(b.height, closeTo(area.height / 2, 1 / scale + 1e-9));
      expect(b.center.dy, closeTo(area.center.dy, 1 / scale + 1e-9));
      for (final v in [b.left, b.top, b.right, b.bottom]) {
        expect(v * scale, closeTo((v * scale).roundToDouble(), 1e-6));
      }
      // Default notifications sit 10 px from the edge, clear of the strip.
      final notifications = const ShellOverlaySettings().notifications.resolve(
        output,
      );
      expect(notifications.overlaps(b.shift(output.topLeft)), false);
    }
    expect(surface.place(r.environment(1, locked: true))!.visible, false);
    expect(surface.place(r.environment(1))!.visible, true);
  });

  testWidgets('Input is only the strip and hover opens after the dwell', (
    t,
  ) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    expect(s.regions, [
      const Rect.fromLTRB(0, 225, 8, 675),
      const Rect.fromLTRB(400, 225, 408, 675),
    ]);
    expect(c.read(shellInteractionRegistryProvider).capturesKeyboard, false);
    final g = await s.mouse(inside);
    for (final outside in [
      const Offset(10, 450),
      const Offset(4, 220),
      const Offset(4, 680),
    ]) {
      await g.moveTo(outside);
      await t.pump(const Duration(seconds: 1));
      expect(sidebar.opened, false, reason: '$outside');
    }
    await g.moveTo(edge1);
    await t.pump(const Duration(milliseconds: 150));
    expect(sidebar.opened, false);
    await t.pump(const Duration(milliseconds: 50));
    expect(sidebar.opened, true);
    expect(sidebar.monitor, 1);
    await s.finish();
  });

  testWidgets('Passing over, pressing and dragging do not open', (t) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    final g = await s.mouse(inside);
    // Crossing to the next monitor passes over that monitor's strip.
    await g.moveTo(edge2);
    await t.pump(const Duration(milliseconds: 60));
    await g.moveTo(const Offset(500, 450));
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    // A click cancels until the pointer leaves.
    await g.moveTo(edge1);
    await g.down(edge1);
    await g.up();
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    await g.moveTo(inside);
    await t.pump();
    // A window dragged to the edge.
    await g.down(inside);
    await g.moveTo(edge1);
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    await g.up();
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    await g.moveTo(inside);
    await t.pump();
    await g.moveTo(edge1);
    await t.pump();
    await t.pump(past);
    expect(sidebar.opened, true);
    await s.finish();
  });

  testWidgets('Second monitor opens its own sidebar, and one is enough', (
    t,
  ) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    final g = await s.mouse(inside);
    await g.moveTo(edge2);
    await t.pump();
    await t.pump(past);
    await r.settle(t);
    expect(sidebar.monitor, 2);
    expect(find.byType(SidebarPanel), findsOneWidget);
    expect(t.getTopLeft(find.byType(SidebarPanel)).dx, 405);
    // Both strips rest while it is open anywhere.
    expect(find.byType(EdgeStrip), findsNothing);
    expect(s.regions.length, 1);
    await s.finish();
  });

  testWidgets('Closing with the pointer on the edge does not reopen', (
    t,
  ) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    final g = await s.mouse(inside);
    await g.moveTo(edge1);
    await t.pump();
    await t.pump(past);
    expect(sidebar.opened, true);
    await r.settle(t);
    sidebar.close();
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(sidebar.opened, false);
    await g.moveTo(const Offset(3, 460));
    await t.pump(const Duration(seconds: 2));
    expect(sidebar.opened, false);
    await g.moveTo(inside);
    await t.pump();
    await g.moveTo(edge1);
    await t.pump();
    await t.pump(past);
    expect(sidebar.opened, true);
    await s.finish();
  });

  testWidgets('Touch opens on an inward swipe only', (t) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    Future<void> swipe(Offset by, {Offset from = edge1}) async {
      final g = await t.startGesture(from, kind: PointerDeviceKind.touch);
      for (var i = 0; i < 10; i++) {
        await g.moveBy(by / 10);
        await t.pump(const Duration(milliseconds: 8));
      }
      await g.up();
      await t.pump();
    }

    await swipe(const Offset(30, 0));
    expect(sidebar.opened, false, reason: 'short');
    await swipe(const Offset(45, 160));
    expect(sidebar.opened, false, reason: 'vertical');
    await swipe(const Offset(-60, 0));
    expect(sidebar.opened, false, reason: 'outward');
    await swipe(const Offset(120, 0), from: const Offset(20, 450));
    expect(sidebar.opened, false, reason: 'starts outside the strip');
    await t.tapAt(edge1, kind: PointerDeviceKind.touch);
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false, reason: 'tap and hold');
    await swipe(const Offset(60, 5), from: edge2);
    expect(sidebar.opened, true);
    expect(sidebar.monitor, 2);
    await s.finish();
  });

  testWidgets('A mouse drag inward is not a touch swipe', (t) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    final g = await t.startGesture(
      edge1,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    addTearDown(g.removePointer);
    await g.moveBy(const Offset(100, 0));
    await g.up();
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    await s.finish();
  });

  testWidgets('Lock, overview, fullscreen rules and the switch remove input', (
    t,
  ) async {
    final c = r.container();
    addTearDown(c.dispose);
    final s = Scene(t, c);
    await s.show();
    Future<void> regions(int count, String reason) async {
      await r.settle(t);
      expect(s.regions.length, count, reason: reason);
    }

    await regions(2, 'idle');
    // A pointer waiting for the dwell when the screen locks opens nothing.
    final g = await s.mouse(inside);
    await g.moveTo(edge1);
    await t.pump(const Duration(milliseconds: 100));
    s.events[1]!.add(r.environment(1, locked: true));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false);
    await regions(1, 'locked');
    s.events[1]!.add(r.environment(1));
    await regions(2, 'unlocked');
    await t.pump(const Duration(seconds: 1));
    expect(sidebar.opened, false, reason: 'pointer was already there');
    await g.moveTo(inside);
    s.events[1]!.add(environment(overview: true));
    await regions(1, 'overview');
    s.events[1]!.add(r.environment(1));

    c.read(r.windows.notifier).update([r.window(fullscreen: true)]);
    await regions(2, 'fullscreen, hiding off');
    s.option(hideFullscreen.id, true);
    await regions(0, 'fullscreen anywhere, hiding on');
    c.read(r.windows.notifier).update([r.window(maximized: true)]);
    await regions(2, 'maximized is not fullscreen');
    s.option(edgeOpens.id, false);
    await regions(0, 'switched off');
    s.option(edgeOpens.id, true);
    await regions(2, 'switched on');
    await s.finish();
  });

  testWidgets('Denial\'s own rule for edges over fullscreen is respected', (
    t,
  ) async {
    final store = MemoryStore(
      const ShellSettings(
        overlays: ShellOverlaySettings(openOverFullscreen: false),
      ),
    );
    final c = started(store);
    final s = Scene(t, c);
    await s.show();
    expect(s.regions.length, 2);
    s.events[1]!.add(environment(fullscreen: true));
    await r.settle(t);
    expect(s.regions.length, 1);
    await s.finish();
    c.dispose();
  });

  testWidgets('Saves the original once, and changes only the hover', (t) async {
    final store = MemoryStore(withDashboard(custom));
    await session(t, store);
    expect(dashboardHoverOriginal.read(store.saved), 'on');
    expect(
      store.saved.overlays.dashboard,
      custom.copyWith(hoverTriggerEnabled: false),
    );
    expect(store.writes.length, 1, reason: 'original and change together');
    final before = withDashboard(custom).toJson();
    final after = store.saved.toJson();
    expect(after['overlays'], isNot(before['overlays']));
    for (final key in before.keys.where(
      (k) => k != 'overlays' && k != 'plugins',
    )) {
      expect(after[key].toString(), before[key].toString(), reason: key);
    }
    // Restart: nothing is written and the original stays.
    await session(t, store);
    expect(store.writes.length, 1);
    expect(dashboardHoverOriginal.read(store.saved), 'on');
  });

  testWidgets('A user who turns the hover back on keeps it', (t) async {
    final store = MemoryStore(withDashboard(custom));
    await session(t, store);
    await session(t, store, (c) {
      final n = c.read(shellSettingsProvider.notifier);
      n.setOverlayPlacement(
        ShellOverlaySurface.dashboard,
        c
            .read(shellSettingsProvider)
            .overlays
            .dashboard
            .copyWith(hoverTriggerEnabled: true),
      );
    });
    expect(dashboardHoverEnabled(store.saved), true);
    await session(t, store);
    expect(dashboardHoverEnabled(store.saved), true);
    expect(dashboardHoverOriginal.read(store.saved), 'on');
  });

  testWidgets('Restore gives the hover back and keeps later changes', (
    t,
  ) async {
    final store = MemoryStore(withDashboard(custom));
    await session(t, store);
    await session(t, store, (c) {
      final n = c.read(shellSettingsProvider.notifier);
      n.setOverlayPlacement(
        ShellOverlaySurface.dashboard,
        c.read(shellSettingsProvider).overlays.dashboard.copyWith(width: 600),
      );
      restoreDashboardHover(c.read(shellSettingsProvider), n);
    });
    expect(store.saved.overlays.dashboard, custom.copyWith(width: 600));
    await session(t, store);
    expect(dashboardHoverEnabled(store.saved), true);
  });

  testWidgets('An edge that was already off is recorded and stays off', (
    t,
  ) async {
    final off = custom.copyWith(hoverTriggerEnabled: false);
    final store = MemoryStore(withDashboard(off));
    await session(t, store, (c) {
      final n = c.read(shellSettingsProvider.notifier);
      restoreDashboardHover(c.read(shellSettingsProvider), n);
    });
    expect(dashboardHoverOriginal.read(store.saved), 'off');
    expect(store.saved.overlays.dashboard, off);
  });

  testWidgets('Nothing is saved before settings load, or if they fail', (
    t,
  ) async {
    final store = MemoryStore(withDashboard(custom))..gate = Completer<void>();
    await session(t, store, (c) async {
      expect(dashboardHoverClaimed(c.read(shellSettingsProvider)), false);
      store.gate!.complete();
      await t.pump();
      await t.pump();
      expect(dashboardHoverClaimed(c.read(shellSettingsProvider)), true);
    });
    expect(
      store.saved.overlays.dashboard,
      custom.copyWith(hoverTriggerEnabled: false),
    );
    final broken = MemoryStore(withDashboard(custom))..failRead = true;
    await session(t, broken);
    expect(broken.writes, isEmpty);
  });

  testWidgets('With the strip off the dashboard edge is left alone', (t) async {
    final store = MemoryStore(
      withDashboard(
        custom,
      ).copyWith(plugins: ShellPluginSettings(values: {edgeOpens.id: false})),
    );
    await session(t, store);
    expect(store.writes, isEmpty);
    expect(dashboardHoverEnabled(store.saved), true);
  });

  testWidgets('Preferences restore and turn off the dashboard edge', (t) async {
    final c = r.container();
    addTearDown(c.dispose);
    await t.pumpWidget(
      r.app(
        c,
        SidebarPanel(
          services: r.Services(),
          initialScreen: SidebarScreen.preferences,
        ),
      ),
    );
    await r.settle(t);
    ShellSettings settings() => c.read(shellSettingsProvider);
    expect(settings().plugins.values, isEmpty, reason: 'showing saves nothing');
    await t.tap(find.text('Turn off dashboard edge'));
    await r.settle(t);
    expect(dashboardHoverEnabled(settings()), false);
    await t.tap(find.text('Restore dashboard edge'));
    await r.settle(t);
    expect(dashboardHoverEnabled(settings()), true);
    expect(dashboardHoverOriginal.read(settings()), 'on');
    await t.pumpWidget(const SizedBox());
  });

  group('Shortcut offer', () {
    Future<(ProviderContainer, r.Shortcuts)> offer(WidgetTester t) async {
      final c = r.container();
      addTearDown(c.dispose);
      await t.pumpWidget(r.app(c, const Material(child: ShortcutOffer())));
      await r.settle(t);
      final n = c.read(shortcutConfigurationProvider.notifier) as r.Shortcuts;
      return (c, n);
    }

    testWidgets('Needs two presses and skips keys in use', (t) async {
      final (_, n) = await offer(t);
      n.taken = {'Super+S'};
      expect((n.validated, n.added.length), (0, 0));
      await t.tap(find.text('Suggest a free shortcut'));
      await r.settle(t);
      expect(n.added, isEmpty);
      await t.tap(find.text('Not now'));
      await r.settle(t);
      expect(n.added, isEmpty);
      await t.tap(find.text('Suggest a free shortcut'));
      await r.settle(t);
      await t.tap(find.text('Add Super+D'));
      await r.settle(t);
      expect(n.added.single.shortcut, 'Super+D');
      expect(
        (n.added.single.target as DenialShortcutPluginActionTarget).id,
        const ToggleSidebar().id,
      );
      expect(find.text('Shortcut: Super+D'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('Never replaces a key taken meanwhile, nor hides failure', (
      t,
    ) async {
      final (_, n) = await offer(t);
      await t.tap(find.text('Suggest a free shortcut'));
      await r.settle(t);
      n.taken = {'Super+S'};
      await t.tap(find.text('Add Super+S'));
      await r.settle(t);
      expect(n.added, isEmpty);
      expect(find.textContaining('now in use'), findsOneWidget);
      n.taken = {...shortcutCandidates};
      await t.tap(find.text('Suggest a free shortcut'));
      await r.settle(t);
      expect(find.textContaining('are in use'), findsOneWidget);
      n
        ..taken = {}
        ..accept = false;
      await t.tap(find.text('Suggest a free shortcut'));
      await r.settle(t);
      await t.tap(find.text('Add Super+S'));
      await r.settle(t);
      expect(find.textContaining('was not saved'), findsOneWidget);
    });
  });
}
