// SPDX-License-Identifier: GPL-3.0-only
/// Geometry only: no recorder, surface lifetime or capture permissions.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

const largestControl = Size(480, 64);
const _least = Size(100, 40);

/// Distance from the closest horizontal and vertical edge of the work area.
class ControlPlace {
  const ControlPlace(this.size, this.right, this.bottom, this.x, this.y);
  final Size size;
  final bool right, bottom;
  final double x, y;

  /// Rounding can put a control that lies at an edge a hair past it, or make it
  /// a hair too large. [read] takes neither.
  factory ControlPlace.of(Rect rect, Rect area) {
    final right = rect.center.dx > area.center.dx;
    final bottom = rect.center.dy > area.center.dy;
    return ControlPlace(
      Size(
        rect.width.clamp(_least.width, largestControl.width),
        rect.height.clamp(_least.height, largestControl.height),
      ),
      right,
      bottom,
      math.max(0, right ? area.right - rect.right : rect.left - area.left),
      math.max(0, bottom ? area.bottom - rect.bottom : rect.top - area.top),
    );
  }

  Rect inArea(Rect area) => containControl(
    Rect.fromLTWH(
      right ? area.right - x - size.width : area.left + x,
      bottom ? area.bottom - y - size.height : area.top + y,
      size.width,
      size.height,
    ),
    area,
  );

  Map<String, Object> toJson() => {
    'w': size.width,
    'h': size.height,
    'r': right,
    'b': bottom,
    'x': x,
    'y': y,
  };

  /// The place on each monitor. One that cannot be read is left out, and the
  /// others stay.
  static Map<String, ControlPlace> read(String text) {
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      return {};
    }
    return {
      if (data is Map<String, dynamic>)
        for (final MapEntry(:key, :value) in data.entries) key: ?_entry(value),
    };
  }

  static ControlPlace? _entry(Object? value) {
    if (value
        case {
          'w': final num w,
          'h': final num h,
          'r': final bool right,
          'b': final bool bottom,
          'x': final num x,
          'y': final num y,
        }
        when w >= _least.width &&
            w <= largestControl.width &&
            h >= _least.height &&
            h <= largestControl.height &&
            x >= 0 &&
            x.isFinite &&
            y >= 0 &&
            y.isFinite) {
      return ControlPlace(
        Size(w.toDouble(), h.toDouble()),
        right,
        bottom,
        x.toDouble(),
        y.toDouble(),
      );
    }
    return null;
  }
}

Rect containControl(Rect rect, Rect area) {
  final width = math.min(rect.width, math.max(0.0, area.width));
  final height = math.min(rect.height, math.max(0.0, area.height));
  return Rect.fromLTWH(
    rect.left.clamp(area.left, area.right - width),
    rect.top.clamp(area.top, area.bottom - height),
    width,
    height,
  );
}

/// Temporary displacement does not replace a saved place.
Rect avoidControl(Rect rect, Rect obstacle, Rect area) {
  if (!rect.overlaps(obstacle)) return rect;
  final choices =
      [
            rect.shift(Offset(obstacle.right + 5 - rect.left, 0)),
            rect.shift(Offset(obstacle.left - 5 - rect.right, 0)),
            rect.shift(Offset(0, obstacle.bottom + 5 - rect.top)),
            rect.shift(Offset(0, obstacle.top - 5 - rect.bottom)),
          ]
          .map((r) => containControl(r, area))
          .where((r) => !r.overlaps(obstacle))
          .toList();
  choices.sort(
    (a, b) => (a.topLeft - rect.topLeft).distanceSquared.compareTo(
      (b.topLeft - rect.topLeft).distanceSquared,
    ),
  );
  return choices.firstOrNull ?? rect;
}

/// Edges are -1, 0, 1. The opposite edge stays fixed while resizing, so the
/// control only grows into the room between that edge and the end of [area].
Rect resizeControl(
  Rect start,
  Offset delta,
  int horizontal,
  int vertical,
  Rect area,
  double minWidth,
) {
  double size(double wanted, double room, double least, double most) =>
      math.max(least, math.min(wanted, math.min(room, most)));
  final w = size(
    start.width + horizontal * delta.dx,
    horizontal < 0 ? start.right - area.left : area.right - start.left,
    minWidth,
    largestControl.width,
  );
  final h = size(
    start.height + vertical * delta.dy,
    vertical < 0 ? start.bottom - area.top : area.bottom - start.top,
    _least.height,
    largestControl.height,
  );
  return containControl(
    Rect.fromLTWH(
      horizontal < 0 ? start.right - w : start.left,
      vertical < 0 ? start.bottom - h : start.top,
      horizontal == 0 ? start.width : w,
      vertical == 0 ? start.height : h,
    ),
    area,
  );
}
