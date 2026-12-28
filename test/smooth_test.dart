// SPDX-License-Identifier: GPL-3.0-only
// The shapes of lib/smooth.dart against their exact coverage. This draws with
// the engine of the tests, which smooths by itself: it proves the geometry,
// not what Denial's screen shows.
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:licorice_nook_bar/smooth.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const width = 80, height = 48;
const white = Color(0xffffffff);

/// How much of each pixel is covered, by row. Drawn in device pixels.
Future<List<double>> draw(void Function(Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.black, BlendMode.src);
  paint(canvas);
  return pixels(await recorder.endRecording().toImage(width, height));
}

Future<List<double>> pixels(ui.Image image) async {
  final bytes = (await image.toByteData())!;
  image.dispose();
  return [for (var i = 0; i < width * height; i++) bytes.getUint8(4 * i) / 255];
}

/// The share of each pixel for which [inside] holds, from 64 points in it.
List<double> exact(bool Function(Offset) inside) => [
  for (var y = 0; y < height; y++)
    for (var x = 0; x < width; x++)
      [
            for (var i = 0; i < 64; i++)
              if (inside(Offset(x + (i % 8 + .5) / 8, y + (i ~/ 8 + .5) / 8)))
                1,
          ].length /
          64,
];

/// The most that one pixel is off, and how much all of them are.
void near(
  List<double> got,
  List<double> want, {
  double worst = 0.2,
  double all = 2,
}) {
  var most = 0.0;
  for (var i = 0; i < got.length; i++) {
    most = max(most, (got[i] - want[i]).abs());
  }
  expect(most, lessThan(worst));
  double sum(List<double> v) => v.reduce((a, b) => a + b);
  expect(sum(got), closeTo(sum(want), max(all, sum(want) * 0.02)));
}

RRect round(double x, double y, double w, double h, double r) =>
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

void main() {
  for (final (name, shape) in [
    ('pill', round(4, 4, 70, 36, 18)),
    ('pill, larger radius than it has room for', round(4, 4, 70, 36, 99)),
    ('circle', round(5, 5, 36, 36, 18)),
    ('tile', round(4, 4, 60, 40, 9)),
    ('square', round(4, 4, 60, 40, 0)),
    ('between pixels', round(4.3, 4.6, 70, 36, 18)),
    ('thin', round(4.5, 4, 3, 40, 9)),
    ('dot', round(9.25, 9.5, 4, 4, 2)),
    (
      'one round side',
      RRect.fromLTRBAndCorners(
        4,
        4,
        64,
        40,
        topLeft: const Radius.circular(17),
        topRight: const Radius.circular(17),
      ),
    ),
  ]) {
    test('Fill: $name', () async {
      near(
        await draw((c) => paintSmooth(c, shape, white, 1)),
        exact(shape.scaleRadii().contains),
      );
    });
    test('See-through, without a seam: $name', () async {
      final got = await draw(
        (c) => paintSmooth(c, shape, white.withValues(alpha: 0.4), 1),
      );
      final want = exact(shape.scaleRadii().contains);
      final whole = [
        for (final (i, v) in want.indexed)
          if (v == 1 && _deep(want, i)) got[i],
      ];
      // A dot has no pixel that is far from its edge.
      if (whole.isNotEmpty) {
        expect(whole.toSet(), hasLength(1));
        expect(whole.first, closeTo(0.4, 0.005));
      }
      // The tests take four samples in a pixel, all with the color of its
      // middle, which can be a little past the edge of the solid part. With
      // one sample, as on Denial's screen, the middle is always inside.
      expect(got.reduce(max), lessThan(0.46));
    });
    test('Outline: $name', () async {
      for (final line in [1.0, 2.0]) {
        final outer = shape.scaleRadii(), inner = outer.deflate(line);
        near(
          await draw((c) => paintSmoothBorder(c, shape, line, white, 1)),
          exact(
            (p) =>
                outer.contains(p) &&
                (inner.width <= 0 || inner.height <= 0 || !inner.contains(p)),
          ),
          worst: 0.3,
        );
      }
    });
    testWidgets('Cut picture: $name', (t) async {
      t.view
        ..physicalSize = Size(1.0 * width, 1.0 * height)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final all = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: all,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              textDirection: TextDirection.ltr,
              children: [
                Positioned.fromRect(
                  rect: shape.outerRect,
                  child: SmoothClip(
                    radius: BorderRadius.only(
                      topLeft: shape.tlRadius,
                      topRight: shape.trRadius,
                      bottomLeft: shape.blRadius,
                      bottomRight: shape.brRadius,
                    ),
                    child: const ColoredBox(color: white),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final got = await t.runAsync(() async {
        final boundary =
            all.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return pixels(await boundary.toImage());
      });
      // Between two pixels the picture has an edge of its own, which fades
      // the row there once more: at most a quarter of a pixel, all around.
      final split = shape.left % 1 != 0 || shape.top % 1 != 0;
      near(
        got!,
        exact(shape.scaleRadii().contains),
        worst: split ? 0.35 : 0.2,
        all: split ? (shape.width + shape.height) / 2 : 2,
      );
    });
  }

  test('Part of a ring', () async {
    const center = Offset(24, 24);
    for (final share in [0.03, 0.3, 0.5, 0.97, 1.0]) {
      final sweep = share * 2 * pi;
      final ends = [
        for (final a in [0.0, sweep])
          center + Offset.fromDirection(a - pi / 2, 18),
      ];
      near(
        await draw((c) => paintSmoothArc(c, center, 18, sweep, 4, white, 1)),
        exact((p) {
          final off = p - center;
          final angle = (off.direction + pi / 2) % (2 * pi);
          return angle <= sweep && (off.distance - 18).abs() <= 2 ||
              ends.any((e) => (p - e).distance <= 2);
        }),
        // Where both ends nearly meet, two faded edges lie on each other.
        worst: share == 0.97 ? 0.35 : 0.2,
      );
    }
  });

  test('A moved shape changes evenly', () async {
    // The middle row of a pill that moves a pixel in ten steps.
    double? before;
    for (var i = 0; i <= 10; i++) {
      final got = await draw(
        (c) => paintSmooth(c, round(4 + i / 10, 4, 60, 36, 18), white, 1),
      );
      final left = got[22 * width + 4], right = got[22 * width + 64];
      expect(left, closeTo(1 - i / 10, 0.15));
      expect(right, closeTo(i / 10, 0.15));
      // Without smoothing it would stay the same, and then jump by 1.
      if (before != null) {
        expect(left, lessThan(before));
        expect(before - left, lessThan(0.24));
      }
      before = left;
    }
  });

  test('Nothing to draw', () async {
    final got = await draw((c) {
      paintSmooth(c, RRect.zero, white, 1);
      paintSmooth(c, round(4, 4, 9, 9, 2), Colors.transparent, 1);
      paintSmoothBorder(c, round(4, 4, 9, 9, 2), 0, white, 1);
      paintSmoothArc(c, const Offset(9, 9), 5, 0, 2, white, 1);
    });
    expect(got.toSet(), {0});
  });

  test('An animation stays smooth, and ends where it should', () {
    final a = SmoothBox(color: white, borderRadius: BorderRadius.circular(4));
    final b = SmoothBox(
      color: Colors.black,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(width: 2),
    );
    for (final t in [0.0, 0.5, 1.0]) {
      expect(Decoration.lerp(a, b, t), isA<SmoothBox>());
    }
    expect(Decoration.lerp(null, b, 0.5), isA<SmoothBox>());
    expect(Decoration.lerp(a, null, 0.5), isA<SmoothBox>());
    final half = Decoration.lerp(a, b, 0.5)! as SmoothBox;
    expect(half.borderRadius, BorderRadius.circular(6));
  });

  test('Every round shape of the sidebar is one of these', () {
    final plain = RegExp(
      r'\b(BoxDecoration|ShapeDecoration|ClipRRect|ClipOval|ClipPath|'
      r'CircleAvatar|RoundedRectangleBorder|StadiumBorder|CircleBorder|Card|'
      r'FilledButton|TextButton|OutlinedButton|IconButton|TextField|Switch|'
      r'Slider|Checkbox|Chip|Dialog)\(|'
      r'\.(drawRRect|drawDRRect|drawCircle|drawOval|drawArc|clipRRect|'
      r'clipPath)\(|Clip\.antiAlias',
    );
    final found = [
      for (final file in Directory('lib').listSync().whereType<File>())
        if (!file.path.endsWith('smooth.dart'))
          for (final line in file.readAsLinesSync())
            if (plain.hasMatch(line)) '${file.path}: ${line.trim()}',
    ];
    // The glow behind the lyrics' dot, which is a blur.
    expect(found, [
      'lib/lyrics_view.dart: '
          'canvas.drawCircle(_dot(item), 5, shadow.toPaint());',
    ]);
  });
}

/// Whether the pixels around [i] are whole too.
bool _deep(List<double> want, int i) => [
  for (var y = -1; y <= 1; y++)
    for (var x = -1; x <= 1; x++) i + y * width + x,
].every((n) => n >= 0 && n < want.length && want[n] == 1);
