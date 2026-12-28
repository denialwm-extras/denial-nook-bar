// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:ui';

import 'package:licorice_nook_bar/recording_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const area = Rect.fromLTRB(9, 35, 995, 795);
  test('Saved places retain the nearest edges after resolution changes', () {
    const rect = Rect.fromLTWH(655, 700, 300, 48);
    final place = ControlPlace.of(rect, area);
    final read = ControlPlace.read(
      jsonEncode({'DP-1': place.toJson()}),
    )['DP-1']!;
    expect(read.inArea(area), rect);
    expect(
      read.inArea(const Rect.fromLTRB(9, 35, 1295, 995)),
      rect.shift(const Offset(300, 200)),
    );
    expect(ControlPlace.read('{invalid'), isEmpty);
    expect(ControlPlace.read('{"DP-1":{"w":999999}}'), isEmpty);
  });
  test('Avoidance does not mutate the saved position', () {
    const rect = Rect.fromLTWH(20, 40, 300, 48);
    final saved = ControlPlace.of(rect, area);
    final sidebar = avoidControl(
      rect,
      const Rect.fromLTWH(0, 0, 400, 800),
      area,
    );
    expect(sidebar.left, 405);
    expect(saved.inArea(area), rect);
    final region = avoidControl(
      rect,
      const Rect.fromLTWH(0, 0, 400, 100),
      area,
    );
    expect(region.overlaps(const Rect.fromLTWH(0, 0, 400, 100)), false);
  });
  test('Resizing keeps the opposite edge fixed and respects limits', () {
    const rect = Rect.fromLTWH(350, 350, 300, 48);
    final resized = resizeControl(
      rect,
      const Offset(-100, -5),
      -1,
      -1,
      area,
      144,
    );
    expect(resized.bottomRight, rect.bottomRight);
    expect(resized.size, const Size(400, 53));
    final small = resizeControl(
      rect,
      const Offset(-1000, -1000),
      1,
      1,
      area,
      184,
    );
    expect(small.size, const Size(184, 40));
    final big = resizeControl(rect, const Offset(1000, 1000), 1, 1, area, 144);
    expect(big.size, const Size(480, 64));
    expect(
      containControl(big.shift(const Offset(-900, -900)), area).topLeft,
      area.topLeft,
    );
  });
  test('A place at an edge survives any size', () {
    for (final (width, height, scale) in [
      (3440, 1440, 1.5),
      (2560, 1440, 1.25),
      (1920, 1080, 1.5),
      (2560, 1600, 1.6),
      (3840, 2160, 1.75),
    ]) {
      final area = Rect.fromLTRB(9, 53, width / scale - 5, height / scale - 5);
      for (var w = (144 * scale).ceil(); w <= 480 * scale; w += 7) {
        for (var h = (40 * scale).ceil(); h <= 64 * scale; h++) {
          final size = Size(w / scale, h / scale);
          for (final corner in [
            const Offset(-9999, -9999),
            const Offset(9999, -9999),
            const Offset(-9999, 9999),
            const Offset(9999, 9999),
          ]) {
            final rect = containControl(corner & size, area).topLeft & size;
            final place = ControlPlace.of(rect, area);
            expect(place.x, greaterThanOrEqualTo(0));
            expect(place.y, greaterThanOrEqualTo(0));
            final text = jsonEncode({'DP-1': place.toJson()});
            final read = ControlPlace.read(text)['DP-1'];
            expect(read, isNotNull, reason: '$scale $size $text');
            expect(read!.inArea(area), rectMoreOrLessEquals(rect));
          }
        }
      }
    }
  });
  test('A size a hair over its limits is still a place', () {
    for (final size in [
      const Size(480.0000000001, 64.0000000001),
      const Size(144, 39.9999999999),
    ]) {
      final place = ControlPlace.of(const Offset(100, 100) & size, area);
      final read = ControlPlace.read(jsonEncode({'DP-1': place.toJson()}));
      expect(read, contains('DP-1'));
    }
  });
  test('A bad entry costs only its own monitor', () {
    final good = ControlPlace.of(
      const Rect.fromLTWH(655, 700, 300, 48),
      area,
    ).toJson();
    for (final bad in <Object?>[
      {...good, 'y': -1.1e-13},
      {...good, 'w': 999999},
      {...good, 'h': '48'},
      {...good}..remove('b'),
      null,
      'text',
      [1],
    ]) {
      final read = ControlPlace.read(
        jsonEncode({'DP-1': good, 'DP-2': bad, 'DP-3': good}),
      );
      expect(read.keys, ['DP-1', 'DP-3'], reason: '$bad');
      expect(read['DP-3']!.toJson(), good);
    }
    expect(ControlPlace.read('[]'), isEmpty);
    expect(ControlPlace.read(''), isEmpty);
  });
  test('The opposite edge stays when pulled past the work area', () {
    // In each corner, and with room on both sides.
    for (final start in const [
      Rect.fromLTWH(9, 35, 300, 48),
      Rect.fromLTWH(695, 35, 300, 48),
      Rect.fromLTWH(9, 747, 300, 48),
      Rect.fromLTWH(695, 747, 300, 48),
      Rect.fromLTWH(100, 45, 300, 48),
      Rect.fromLTWH(600, 740, 300, 48),
    ]) {
      for (final x in [-1, 0, 1]) {
        for (final y in [-1, 0, 1]) {
          for (final pull in [-900.0, -180.0, -30.0, 5.0, 30.0, 180.0, 900.0]) {
            final now = resizeControl(
              start,
              Offset(x * pull, y * pull),
              x,
              y,
              area,
              144,
            );
            final reason = '$start $x $y $pull';
            expect(now.expandToInclude(area), area, reason: reason);
            if (x >= 0) expect(now.left, start.left, reason: reason);
            if (x <= 0) expect(now.right, start.right, reason: reason);
            if (y >= 0) expect(now.top, start.top, reason: reason);
            if (y <= 0) expect(now.bottom, start.bottom, reason: reason);
            expect(now.width, inInclusiveRange(144, 480), reason: reason);
            expect(now.height, inInclusiveRange(40, 64), reason: reason);
          }
        }
      }
    }
  });
}
