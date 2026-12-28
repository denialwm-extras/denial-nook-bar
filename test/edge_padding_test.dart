// SPDX-License-Identifier: GPL-3.0-only
// The strip where window padding, the monitor's position and the shell's own
// scale separate the work area from the screen edge. Work areas come from the
// SDK's own calculation, and the bar from the same display layout.
import 'dart:ui' show PointerDeviceKind;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/panel_area.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const surface = SidebarEdgeSurface();
const pixels = Size(3440, 1440);

typedef Placed = ({ShellSurfaceEnvironment e, DisplayLayout layout});

/// What the host builds for one output, in the same order: the work area in
/// screen units, then both rectangles in shell units.
Placed environment({
  double padding = 0,
  Offset origin = Offset.zero,
  double scale = 1.5,
  double shellScale = 1,
  double bar = 0,
  PanelEdge side = PanelEdge.top,
}) {
  final output = DisplayOutput(
    monitorId: 1,
    name: 'DP-1',
    logicalRect: origin & (pixels / scale),
    pixelSize: pixels,
    scale: scale,
    refreshRate: 60,
  );
  final layout = DisplayLayout(
    epoch: 0,
    globalOrigin: Offset.zero,
    logicalSize: pixels / scale,
    pixelSize: pixels,
    engineScale: scale,
    tickerMonitorId: 1,
    systemBarMonitorId: 1,
    systemBarSide: side,
    systemBarThickness: bar,
    maximizePadding: padding,
    outputs: [output],
    shellMetrics: {
      if (shellScale != 1)
        1: OutputShellMetrics(
          scale: shellScale,
          systemBarThickness: bar * shellScale,
          maximizePadding: padding * shellScale,
        ),
    },
  );
  final e = ShellSurfaceEnvironment.scaled(
    ShellSurfaceEnvironment(
      output: output,
      workArea: layout.workAreaOf(output),
      isMainOutput: true,
      workspaceId: 1,
      fullscreen: false,
      overview: false,
      desktopVisible: false,
      wallpaperSelectorVisible: false,
      locked: false,
      settings: const ShellSettings(),
      defaultOutputSelected: true,
    ),
    shellScale,
  );
  return (e: e, layout: layout);
}

/// The strip and the panel on the output, in shell units.
Rect strip(Placed p) => stripRect(p.e, panelInsets(p.e, p.layout));
Rect panel(Placed p) => panelRect(p.e, panelInsets(p.e, p.layout));

/// The strip in device pixels of its own monitor.
Rect devicePixels(Placed p, double scale) {
  final b = p.e
      .toScreen(strip(p).shift(p.e.output.logicalRect.topLeft))
      .shift(-p.e.screenRect.topLeft);
  return Rect.fromLTRB(
    b.left * scale,
    b.top * scale,
    b.right * scale,
    b.bottom * scale,
  );
}

/// Rests a mouse on device pixel ([x], 720) of the monitor and expects the
/// sidebar to open after the dwell, and not before.
Future<void> hoverOpens(
  WidgetTester t,
  Placed p, {
  required double scale,
  required double x,
}) async {
  final e = p.e;
  final c = r.container(displays: p.layout);
  addTearDown(c.dispose);
  final screen = e.screenRect;
  t.view.devicePixelRatio = scale;
  t.view.physicalSize = Size(screen.right * scale, screen.bottom * scale);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    r.app(
      c,
      Stack(
        children: [
          Positioned.fromRect(
            rect: e.toScreen(surface.place(e)!.bounds),
            child: ShellScaleViewport(
              scale: e.shellScale,
              child: SidebarEdgeView(
                surface: ShellSurfaceContext(
                  environment: e,
                  events: const Stream.empty(),
                  services: r.Services(),
                ),
              ),
            ),
          ),
        ],
      ),
      size: Size(screen.right, screen.bottom),
      dpr: scale,
    ),
  );
  await t.pump(const Duration(milliseconds: 500));
  final g = await t.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(g.removePointer);
  await g.addPointer(location: screen.center);
  await t.pump();
  await g.moveTo(screen.topLeft + Offset(x / scale, 720 / scale));
  await t.pump();
  await t.pump(const Duration(milliseconds: 170));
  expect(sidebar.opened, false, reason: 'before the dwell');
  await t.pump(const Duration(milliseconds: 20));
  expect(sidebar.opened, true, reason: 'resting on device pixel $x');
  expect(sidebar.monitor, 1);
  sidebar.close();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(base.loadReviewFonts);
  tearDown(() => sidebar.close());

  test(
    '22 px padding, 3440x1440 at 1.5: strip and panel start at the real edge',
    () {
      final p = environment(padding: 22);
      final e = p.e;
      // The padding is real: the SDK's work area starts inside the edge.
      expect(e.workArea.left, closeTo(22, 1e-9));
      final b = strip(p);
      expect(b.left, 0);
      expect(b.width, closeTo(8, 1e-9));
      expect(b.height, closeTo(480, 1 / 1.5));
      expect(b.center.dy, closeTo(480, 1 / 1.5));
      final open = panel(p);
      expect(open.left, closeTo(5, 1 / 1.5));
      expect(open.width, closeTo(450, 1 / 1.5));
      expect(open.top, closeTo(5, 1 / 1.5));
      expect(open.bottom, closeTo(955, 1 / 1.5));
      // Both fit in the surface that the host clips them to.
      for (final (s, r) in [
        (surface.place(e)!.bounds, b),
        (const SidebarSurface().place(e)!.bounds, open),
      ]) {
        expect(s.left, 0);
        expect(s.right, greaterThanOrEqualTo(r.right));
        expect(s.height, 960);
      }
    },
  );

  // The first pixel's left side, where a clamped pointer stops, and middle.
  for (final x in [0.0, 0.5]) {
    testWidgets('22 px padding: a mouse resting on pixel $x opens it', (
      t,
    ) async {
      await hoverOpens(t, environment(padding: 22), scale: 1.5, x: x);
    });
  }

  test('Both stay clear of a bar on any edge and ignore other padding', () {
    for (final padding in [0.0, 22.0]) {
      for (final shellScale in [1.0, 1.25]) {
        Placed at(PanelEdge side) => environment(
          padding: padding,
          bar: 32,
          side: side,
          shellScale: shellScale,
        );
        final height = 960 / shellScale;
        final top = at(PanelEdge.top), bottom = at(PanelEdge.bottom);
        final left = at(PanelEdge.left);
        const near = 1.0;
        expect(panel(top).top, closeTo(37, near));
        expect(panel(top).bottom, closeTo(height - 5, near));
        expect(panel(top).left, closeTo(5, near));
        expect(strip(top).center.dy, closeTo((height + 32) / 2, near));
        expect(panel(bottom).top, closeTo(5, near));
        expect(panel(bottom).bottom, closeTo(height - 37, near));
        expect(strip(left).left, closeTo(32, near));
        expect(panel(left).left, closeTo(37, near));
        expect(panel(left).width, closeTo(450, near));
        expect(
          const SidebarSurface().place(left.e)!.bounds.right,
          greaterThanOrEqualTo(panel(left).right),
        );
      }
    }
  });

  test('A 33 px bar at 1.5 leaves the exact height from the design', () {
    final p = environment(bar: 33);
    expect(panel(p).top, closeTo(38, 1e-9));
    expect(panel(p).height, closeTo(916 + 2 / 3, 1e-9));
  });

  test('Every padding, origin and shell scale: real edge, whole pixels', () {
    for (final padding in [0.0, 22.0]) {
      for (final origin in [
        Offset.zero,
        const Offset(1920, 0),
        const Offset(1003, 217),
        const Offset(-2560, -300),
      ]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          for (final shellScale in [1.0, 0.8, 1.25, 1.3]) {
            final reason = '$padding $origin $scale $shellScale';
            final p = environment(
              padding: padding,
              origin: origin,
              scale: scale,
              shellScale: shellScale,
            );
            final e = p.e;
            // Output and work area are in one unit, whatever the shell scale.
            expect(
              e.workArea.left - e.output.logicalRect.left,
              closeTo(padding, 1e-6),
              reason: reason,
            );
            final b = devicePixels(p, scale);
            expect(b.left, closeTo(0, 1e-6), reason: reason);
            expect(
              b.width,
              closeTo(8 * scale * shellScale, 0.5 + 1e-6),
              reason: reason,
            );
            for (final v in [b.left, b.top, b.right, b.bottom]) {
              expect(v, closeTo(v.roundToDouble(), 1e-6), reason: reason);
            }
          }
        }
      }
    }
  });

  for (final padding in [0.0, 22.0]) {
    testWidgets(
      'Padding $padding, monitor away from 0,0, shell scale 1.25: opens',
      (t) async {
        await hoverOpens(
          t,
          environment(
            padding: padding,
            origin: const Offset(1003, 217),
            shellScale: 1.25,
          ),
          scale: 1.5,
          x: 0.5,
        );
      },
    );
  }
}
