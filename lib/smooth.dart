// SPDX-License-Identifier: GPL-3.0-only
/// Rounded shapes with an even edge.
///
/// Denial draws the panel without multisampling. There, Flutter's own rounded
/// rectangles and clips end in hard steps. Everything here is one mesh with an
/// edge that fades over one device pixel: inside and outside of the true
/// outline by half a pixel each. On whole pixels a straight side stays sharp.
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Collects the triangles of one color. A point is solid or clear, and the
/// engine fades from one to the other.
class _Mesh {
  _Mesh(Color color, int points, int triangles)
    : _solid = color.toARGB32(),
      _points = Float32List(2 * points),
      _colors = Int32List(points),
      _corners = Uint16List(3 * triangles);

  final int _solid;
  final Float32List _points;
  final Int32List _colors;
  final Uint16List _corners;
  int _point = 0, _corner = 0;

  int add(double x, double y, {bool faded = false}) {
    _points[2 * _point] = x;
    _points[2 * _point + 1] = y;
    _colors[_point] = faded ? _solid & 0xffffff : _solid;
    return _point++;
  }

  void triangle(int a, int b, int c) {
    _corners[_corner++] = a;
    _corners[_corner++] = b;
    _corners[_corner++] = c;
  }

  void quad(int a, int b, int c, int d) {
    triangle(a, b, c);
    triangle(a, c, d);
  }

  /// Between two closed lines of [count] points, which start at [a] and [b].
  void ring(int a, int b, int count) {
    for (var i = 0; i < count; i++) {
      final next = (i + 1) % count;
      quad(a + i, b + i, b + next, a + next);
    }
  }

  void draw(Canvas canvas, [BlendMode blend = BlendMode.srcOver]) {
    assert(_point * 2 == _points.length && _corner == _corners.length);
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      _points,
      colors: _colors,
      indices: _corners,
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint()..blendMode = blend);
    vertices.dispose();
  }
}

/// The parts of a quarter turn that keep a curve within a twentieth of a
/// device pixel.
int _steps(double radius, double pixel) =>
    max(2, (sqrt(radius / pixel) * 2.5).ceil());

/// Quarter turns by their number of parts: the cosine and sine of each point.
final _turns = <int, Float64List>{};
Float64List _turn(int steps) => _turns[steps] ??= Float64List.fromList([
  for (var i = 0; i <= steps; i++) ...[
    cos(i / steps * pi / 2),
    sin(i / steps * pi / 2),
  ],
]);

/// Adds the outline of [shape], moved outwards by [by], and gives its first
/// point. Each corner has [steps] parts.
int _outline(
  _Mesh mesh,
  RRect shape,
  double by,
  int steps, {
  bool faded = false,
}) {
  final first = mesh._point;
  final turn = _turn(steps);
  void corner(double x, double y, double radius, double sx, double sy) {
    final round = max(0.0, radius + by);
    // The center of the curve is as far from both sides.
    final cx = x - sx * (round - by), cy = y - sy * (round - by);
    // Clockwise: two of the corners start at their upright side.
    final upright = sx == sy ? 0 : 1;
    for (var i = 0; i <= steps; i++) {
      mesh.add(
        cx + sx * round * turn[2 * i + upright],
        cy + sy * round * turn[2 * i + 1 - upright],
        faded: faded,
      );
    }
  }

  corner(shape.left, shape.top, shape.tlRadiusX, -1, -1);
  corner(shape.right, shape.top, shape.trRadiusX, 1, -1);
  corner(shape.right, shape.bottom, shape.brRadiusX, 1, 1);
  corner(shape.left, shape.bottom, shape.blRadiusX, -1, 1);
  return first;
}

double _largest(RRect shape) => max(
  max(shape.tlRadiusX, shape.trRadiusX),
  max(shape.blRadiusX, shape.brRadiusX),
);

/// Fills [shape]. [pixel] is one device pixel.
void paintSmooth(Canvas canvas, RRect shape, Color color, double pixel) {
  if (shape.isEmpty || color.a == 0) return;
  shape = shape.scaleRadii();
  // A shape thinner than a pixel has no solid part.
  final half = min(pixel, shape.shortestSide) / 2;
  final steps = _steps(_largest(shape), pixel), count = 4 * (steps + 1);
  final mesh = _Mesh(color, 2 * count, 3 * count - 2);
  final solid = _outline(mesh, shape, -half, steps);
  for (var i = 1; i < count - 1; i++) {
    mesh.triangle(solid, solid + i, solid + i + 1);
  }
  mesh
    ..ring(solid, _outline(mesh, shape, half, steps, faded: true), count)
    ..draw(canvas);
}

/// Draws a line of [width] along the inside of [shape].
void paintSmoothBorder(
  Canvas canvas,
  RRect shape,
  double width,
  Color color,
  double pixel,
) {
  if (shape.isEmpty || width <= 0 || color.a == 0) return;
  if (2 * width >= shape.shortestSide) {
    return paintSmooth(canvas, shape, color, pixel);
  }
  shape = shape.scaleRadii();
  final half = min(pixel, width) / 2;
  final steps = _steps(_largest(shape), pixel), count = 4 * (steps + 1);
  final mesh = _Mesh(color, 4 * count, 6 * count);
  final lines = [
    _outline(mesh, shape, half, steps, faded: true),
    _outline(mesh, shape, -half, steps),
    _outline(mesh, shape, half - width, steps),
    _outline(mesh, shape, -half - width, steps, faded: true),
  ];
  for (var i = 0; i < 3; i++) {
    mesh.ring(lines[i], lines[i + 1], count);
  }
  mesh.draw(canvas);
}

/// Draws the share [sweep], in radians, of a circle, clockwise from the top.
/// The line is [width] wide and has round ends.
void paintSmoothArc(
  Canvas canvas,
  Offset center,
  double radius,
  double sweep,
  double width,
  Color color,
  double pixel,
) {
  if (sweep <= 0 || color.a == 0) return;
  if (sweep >= 2 * pi) {
    final area = Rect.fromCircle(center: center, radius: radius + width / 2);
    return paintSmoothBorder(
      canvas,
      RRect.fromRectAndRadius(area, Radius.circular(radius + width / 2)),
      width,
      color,
      pixel,
    );
  }
  final half = min(pixel, width) / 2, thick = width / 2;
  final steps = max(
    1,
    (_steps(radius + thick, pixel) * sweep / (pi / 2)).ceil(),
  );
  final turn = 2 * _steps(thick, pixel);
  // Around the line: its outer side, the far end, its inner side, the start.
  final count = 2 * (steps + turn);
  final mesh = _Mesh(color, 2 * count, 3 * count - 2);
  void around({required bool faded}) {
    final from = faded ? thick + half : thick - half;
    void at(double along, double facing) {
      final point =
          center +
          Offset.fromDirection(along, radius) +
          Offset.fromDirection(facing, from);
      mesh.add(point.dx, point.dy, faded: faded);
    }

    const start = -pi / 2;
    final end = start + sweep;
    for (var i = 0; i <= steps; i++) {
      final angle = start + sweep * i / steps;
      at(angle, angle);
    }
    for (var i = 1; i < turn; i++) {
      at(end, end + pi * i / turn);
    }
    for (var i = steps; i >= 0; i--) {
      final angle = start + sweep * i / steps;
      at(angle, angle + pi);
    }
    for (var i = 1; i < turn; i++) {
      at(start, start + pi + pi * i / turn);
    }
  }

  around(faded: false);
  around(faded: true);
  mesh.ring(0, count, count);
  final inner = steps + turn, last = inner + steps;
  for (var i = 0; i < steps; i++) {
    mesh.quad(i, i + 1, last - i - 1, last - i);
  }
  for (var i = steps; i < inner - 1; i++) {
    mesh.triangle(inner, i, i + 1);
  }
  for (var i = last; i < count - 1; i++) {
    mesh.triangle(0, i, i + 1);
  }
  mesh.draw(canvas);
}

/// Takes away what is outside of [shape], up to one pixel around it.
void _cutSmooth(Canvas canvas, RRect shape, double pixel) {
  shape = shape.scaleRadii();
  final half = pixel / 2;
  final steps = _steps(_largest(shape), pixel), each = steps + 1;
  final mesh = _Mesh(const Color(0xff000000), 8 * each + 4, 12 * each + 4);
  final kept = _outline(mesh, shape, -half, steps, faded: true);
  final gone = _outline(mesh, shape, half, steps);
  mesh.ring(kept, gone, 4 * each);
  final area = shape.outerRect.inflate(pixel);
  final far = mesh.add(area.left, area.top);
  mesh
    ..add(area.right, area.top)
    ..add(area.right, area.bottom)
    ..add(area.left, area.bottom);
  for (var side = 0; side < 4; side++) {
    final first = gone + side * each, next = (side + 1) % 4;
    for (var i = first; i < first + steps; i++) {
      mesh.triangle(far + side, i, i + 1);
    }
    mesh.quad(far + side, first + steps, gone + next * each, far + next);
  }
  mesh.draw(canvas, BlendMode.dstOut);
}

/// A [BoxDecoration] of one color, one even border, or both, with smooth
/// edges. It replaces [BoxDecoration] everywhere in the sidebar.
class SmoothBox extends BoxDecoration {
  const SmoothBox({super.color, super.border, super.borderRadius, super.shape});

  static SmoothBox? _smooth(BoxDecoration? box) => box == null
      ? null
      : SmoothBox(
          color: box.color,
          border: box.border,
          borderRadius: box.borderRadius,
          shape: box.shape,
        );

  // An animated widget paints what these two give.
  @override
  SmoothBox? lerpFrom(Decoration? a, double t) => _smooth(super.lerpFrom(a, t));
  @override
  SmoothBox? lerpTo(Decoration? b, double t) => _smooth(super.lerpTo(b, t));

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _SmoothPainter(this);
}

class _SmoothPainter extends BoxPainter {
  _SmoothPainter(this.box);
  final SmoothBox box;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final pixel = 1 / (configuration.devicePixelRatio ?? 1);
    final area = offset & configuration.size!;
    final shape = box.shape == BoxShape.circle
        ? RRect.fromRectAndRadius(
            Rect.fromCircle(center: area.center, radius: area.shortestSide / 2),
            Radius.circular(area.shortestSide / 2),
          )
        : (box.borderRadius ?? BorderRadius.zero)
              .resolve(configuration.textDirection)
              .toRRect(area);
    final border = box.border;
    assert(border == null || border.isUniform, 'Only one even border');
    final side = switch (border?.top) {
      final side? when side.style != BorderStyle.none && side.width > 0 => side,
      _ => null,
    };
    if (box.color case final color?) {
      // Under an opaque border the fill ends before the border does, or its
      // color would show in the border's faded edge.
      final under = side != null && side.color.a == 1 && side.strokeInset > 0
          ? shape.deflate(side.strokeInset / 2)
          : shape;
      paintSmooth(canvas, under, color, pixel);
    }
    if (side != null) {
      paintSmoothBorder(
        canvas,
        shape.inflate(side.strokeOutset),
        side.width,
        side.color,
        pixel,
      );
    }
  }
}

/// Cuts a picture to a smooth shape, in a layer as large as the picture. Only
/// for a picture that reaches the corners: colors use [SmoothBox].
class SmoothClip extends SingleChildRenderObjectWidget {
  const SmoothClip({super.key, required this.radius, super.child});

  /// Ends at a pill or a circle when it is larger than the picture allows.
  final BorderRadius radius;

  @override
  RenderSmoothClip createRenderObject(BuildContext context) =>
      RenderSmoothClip(radius, 1 / MediaQuery.devicePixelRatioOf(context));
  @override
  void updateRenderObject(
    BuildContext context,
    RenderSmoothClip renderObject,
  ) => renderObject
    ..radius = radius
    ..pixel = 1 / MediaQuery.devicePixelRatioOf(context);
}

class RenderSmoothClip extends RenderProxyBox {
  RenderSmoothClip(this._radius, this._pixel);

  BorderRadius get radius => _radius;
  BorderRadius _radius;
  set radius(BorderRadius value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  double _pixel;
  set pixel(double value) {
    if (value == _pixel) return;
    _pixel = value;
    markNeedsPaint();
  }

  @override
  Rect describeApproximatePaintClip(RenderObject child) => Offset.zero & size;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) return;
    final area = offset & size, shape = radius.toRRect(area);
    if (needsCompositing) {
      // A child with layers of its own cannot be drawn into this one.
      layer = context.pushClipRRect(
        true,
        offset,
        Offset.zero & size,
        radius.toRRect(Offset.zero & size),
        super.paint,
        oldLayer: layer as ClipRRectLayer?,
      );
      return;
    }
    layer = null;
    final around = area.inflate(_pixel / 2);
    context.canvas
      ..save()
      ..clipRect(around)
      ..saveLayer(around, Paint());
    super.paint(context, offset);
    _cutSmooth(context.canvas, shape, _pixel);
    context.canvas
      ..restore()
      ..restore();
  }
}
