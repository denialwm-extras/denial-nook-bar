// SPDX-License-Identifier: GPL-3.0-only
/// Where the panel and the edge strip go on one output.
///
/// The work area cannot tell: it also keeps window padding off every free
/// edge. The bar and the reservations come from the display layout instead.
library;

import 'dart:math' as math;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';

import 'edge_strip.dart';

const panelWidth = 450.0;
const panelMargin = 5.0;

/// The output with [monitorId], or the main one without an id.
DisplayOutput? outputOf(DisplayLayout? layout, int? monitorId) =>
    monitorId == null
    ? layout?.mainOutput
    : layout?.outputs.where((o) => o.monitorId == monitorId).firstOrNull;

/// What the system bar and other plugins keep free on the edges of this
/// output, in the units of [environment].
///
/// Nothing while a window is fullscreen here, because Denial then hides the
/// bar, and nothing before the first layout arrives.
EdgeInsets panelInsets(
  ShellSurfaceEnvironment environment,
  DisplayLayout? layout,
) {
  if (layout == null || environment.fullscreen) return EdgeInsets.zero;
  final id = environment.output.monitorId;
  final output = layout.outputs.where((o) => o.monitorId == id).firstOrNull;
  if (output == null || output.inputOnly) return EdgeInsets.zero;
  final area = output.logicalRect;
  final bar = layout.systemBarRectFor(output);
  final scaled = layout.shellMetrics[id]?.reservationThicknesses;

  double inset(PanelEdge side) {
    var reserved = 0.0;
    for (final (index, r) in layout.edgeReservations.indexed) {
      if (r.side != side || !r.monitorIds.contains(id)) continue;
      final thickness = scaled != null && index < scaled.length
          ? scaled[index]
          : r.thickness;
      if (thickness.isFinite) reserved = math.max(reserved, thickness);
    }
    final extent = side.isHorizontal ? area.height : area.width;
    reserved = math.min(reserved, extent / 2);
    final ownBar = bar.isEmpty || layout.systemBarSide != side
        ? 0.0
        : switch (side) {
            PanelEdge.left => bar.right - area.left,
            PanelEdge.top => bar.bottom - area.top,
            PanelEdge.right => area.right - bar.left,
            PanelEdge.bottom => area.bottom - bar.top,
            PanelEdge.hidden => 0.0,
          };
    // The layout is in screen units, the environment in shell units.
    final shell = environment.shellScale;
    return math.max(ownBar, reserved) / (shell > 0 ? shell : 1);
  }

  return EdgeInsets.fromLTRB(
    inset(PanelEdge.left),
    inset(PanelEdge.top),
    inset(PanelEdge.right),
    inset(PanelEdge.bottom),
  );
}

double _scaleOf(ShellSurfaceEnvironment e) =>
    e.output.scale > 0 ? e.output.scale : 1.0;

// A hair of tolerance, so 40.00000001 does not become the next pixel.
double _up(double v, double scale) => (v * scale - 1e-6).ceil() / scale;
double _down(double v, double scale) => (v * scale + 1e-6).floor() / scale;

/// The open panel, counted from the output's top left corner, on whole device
/// pixels and never closer than the margin to a bar.
Rect panelRect(ShellSurfaceEnvironment e, EdgeInsets insets) {
  final scale = _scaleOf(e);
  final size = e.output.logicalRect.size;
  final left = _up(insets.left + panelMargin, scale);
  final top = _up(insets.top + panelMargin, scale);
  return Rect.fromLTRB(
    left,
    top,
    math.max(
      left,
      _down(math.min(left + panelWidth, size.width - panelMargin), scale),
    ),
    math.max(top, _down(size.height - insets.bottom - panelMargin, scale)),
  );
}

/// The edge strip, counted from the output's top left corner: right after a
/// bar on the left, halfway up the height that the bar leaves.
Rect stripRect(ShellSurfaceEnvironment e, EdgeInsets insets) {
  final size = e.output.logicalRect.size;
  return edgeStripBounds(
    area: Rect.fromLTRB(
      insets.left,
      insets.top,
      math.max(insets.left, size.width - insets.right),
      math.max(insets.top, size.height - insets.bottom),
    ),
    scale: _scaleOf(e),
  );
}

/// A surface at the output's left edge with its full height. It is wide enough
/// for [width] after whatever the left edge can hold. The view inside decides
/// the exact place, because only it can follow the bar.
Rect surfaceBounds(ShellSurfaceEnvironment e, double width) {
  final output = e.output.logicalRect;
  final scale = _scaleOf(e);
  final taken = math.max(0.0, e.workArea.left - output.left);
  final wanted = math.min(output.width, width + taken);
  return Rect.fromLTWH(
    output.left,
    output.top,
    math.min(output.width, _up(wanted, scale)),
    output.height,
  );
}
