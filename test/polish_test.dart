// SPDX-License-Identifier: GPL-3.0-only
// What the look promises, measured in pixels: contrast over the worst
// background, even corners and a one pixel outline.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:licorice_nook_bar/cable.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/header.dart';
import 'package:licorice_nook_bar/look.dart';
import 'package:licorice_nook_bar/options.dart';
import 'package:licorice_nook_bar/panel.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'cable_test.dart' as wired;
import 'cable_test.dart' show cable;
import 'fakes.dart';
import 'first_page_test.dart' show load;
import 'page_test.dart' show open, starts;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const size = Size(520, 960);
const place = Offset(6, 6);

/// The panel over one flat color, by default the worst: white behind the dark
/// theme and black behind the light one.
Future<ProviderContainer> show(
  WidgetTester t, {
  bool dark = true,
  double dpr = 1,
  double textScale = 1,
  Size screen = size,
  Color? behind,
  ShellTransparencyMode mode = ShellTransparencyMode.blur,
  double? transparent,
}) async {
  t.view
    ..physicalSize = screen * dpr
    ..devicePixelRatio = dpr;
  addTearDown(t.view.reset);
  final c = r.container(
    populated: true,
    network: everyday.network,
    bluetooth: everyday.bluetooth,
    messages: everyday.messages,
    clock: () => DateTime(2030, 1, 1, 12),
    profile: Stream.value((name: 'Test person', photo: '')),
    cable: Stream.value(cable(CableStep.connected, primary: wired.ethernet)),
  );
  addTearDown(c.dispose);
  if (transparent != null) {
    c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(transparency.id, transparent);
  }
  await t.pumpWidget(
    r.app(
      c,
      ColoredBox(
        color: behind ?? (dark ? Colors.white : Colors.black),
        child: Stack(
          children: [
            Positioned(
              left: place.dx,
              top: place.dy,
              width: 450,
              height: screen.height - 12,
              child: SidebarPanel(services: r.Services()),
            ),
          ],
        ),
      ),
      dark: dark,
      dpr: dpr,
      size: screen,
      textScale: textScale,
      mode: mode,
    ),
  );
  await open(t);
  await load(t);
  return c;
}

/// Takes the panel away, so that no clock is left running.
Future<void> done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

class Pixels {
  Pixels(this.bytes, this.width, this.height);
  final ByteData bytes;
  final int width, height;
  Color at(int x, int y) {
    final v = bytes.getUint32((y * width + x) * 4);
    return Color((v & 0xff) << 24 | v >> 8);
  }

  /// The color most of [area] has, which is what the text stands on.
  Color most(Rect area) {
    final seen = <Color, int>{};
    for (var y = math.max(0, area.top.floor()); y < area.bottom; y++) {
      for (var x = math.max(0, area.left.floor()); x < area.right; x++) {
        if (x < width && y < height) {
          seen.update(at(x, y), (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    return seen.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
}

Future<Pixels> shoot(WidgetTester t) async {
  final view = t.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final area = Offset.zero & t.view.physicalSize;
  return (await t.runAsync(() async {
    final image = await layer.toImage(area);
    final bytes = await image.toByteData();
    final p = Pixels(bytes!, image.width, image.height);
    image.dispose();
    return p;
  }))!;
}

/// The contrast of each text under [root] with the pixels it stands on.
Map<String, double> texts(WidgetTester t, Pixels p, Element root) {
  final screen = Offset.zero & t.view.physicalSize;
  final dpr = t.view.devicePixelRatio;
  final found = <String, double>{};
  void visit(Element e) {
    final o = e.widget is RichText ? e.renderObject : null;
    if (o is RenderParagraph && o.hasSize && !o.size.isEmpty) {
      final color = o.text.style?.color;
      final text = o.text.toPlainText();
      var area = MatrixUtils.transformRect(
        o.getTransformTo(null),
        Offset.zero & o.size,
      );
      if (dpr != 1 && area.width < o.size.width * dpr - 1) {
        area = Rect.fromPoints(area.topLeft * dpr, area.bottomRight * dpr);
      }
      final icon = o.text.style?.fontFamily?.contains('Material') ?? false;
      final all =
          screen.contains(area.topLeft) &&
          screen.contains(area.bottomRight - const Offset(1, 1));
      // Not what a screen or a closing tooltip covers.
      final hit = HitTestResult();
      t.binding.hitTestInView(hit, area.center / dpr, t.view.viewId);
      final shown = hit.path.any((h) => h.target == o);
      if (color != null && !icon && all && shown && text.trim().isNotEmpty) {
        final under = p.most(area);
        found[text] = contrast(Color.alphaBlend(color, under), under);
      }
    }
    e.visitChildren(visit);
  }

  visit(root);
  return found;
}

void main() {
  setUpAll(base.loadReviewFonts);
  // As on Linux. A test thinks it is on a phone, which has no pointer.
  setUp(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional,
  );
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  group('Contrast over the worst background', () {
    for (final (mode, transparent) in [
      for (final mode in ShellTransparencyMode.values) (mode, null),
      (ShellTransparencyMode.blur, 90.0),
    ]) {
      final own = transparent == null ? '' : ', ${transparent.round()}%';
      for (final dark in [true, false]) {
        testWidgets('${mode.name}$own, ${dark ? 'dark' : 'light'}', (t) async {
          await show(t, dark: dark, mode: mode, transparent: transparent);
          final low = <String>[];
          void check(String when, Map<String, double> found) {
            expect(found, isNotEmpty, reason: when);
            for (final MapEntry(:key, :value) in found.entries) {
              printOnFailure('$when: $key ${value.toStringAsFixed(2)}');
              if (value < 4.5) low.add('$when: $key $value');
            }
          }

          final page = t.element(find.byType(SidebarPanel));
          check('page', texts(t, await shoot(t), page));
          // Every button with a text, under the pointer and pressed.
          Future<void> buttons(String where) async {
            var p = await shoot(t);
            final parts = [
              for (final e in find.byType(Pressable).evaluate())
                if ((e.widget as Pressable).onTap != null &&
                    texts(t, p, e).isNotEmpty)
                  e,
            ];
            expect(parts, isNotEmpty, reason: where);
            for (final e in parts) {
              final label = (e.widget as Pressable).label;
              final part = find.byElementPredicate((other) => other == e);
              final area = t.getRect(part);
              final spot = area.center;
              final rest = p.most(area);
              final hand = await t.createGesture(
                kind: ui.PointerDeviceKind.mouse,
              );
              await hand.addPointer(location: const Offset(515, 955));
              await hand.moveTo(spot);
              await t.pump();
              await r.settle(t);
              p = await shoot(t);
              final hovered = p.most(area);
              expect(hovered, isNot(rest), reason: '$label under the pointer');
              check('$where, hover', texts(t, p, e));
              await hand.down(spot);
              // A press counts after 100 ms, and then the color moves. After
              // 500 ms it is a long one.
              await t.pump(const Duration(milliseconds: 120));
              await t.pump(const Duration(milliseconds: 220));
              p = await shoot(t);
              expect(p.most(area), isNot(anyOf(rest, hovered)), reason: label);
              check('$where, pressed', texts(t, p, e));
              await hand.cancel();
              await hand.removePointer();
              await r.settle(t);
              p = await shoot(t);
            }
          }

          await buttons('page');
          for (final label in [
            'Test chat',
            'Ethernet',
            'Bluetooth',
            'Capture settings',
            'Sidebar preferences',
            'Power',
          ]) {
            await t.tap(starts(label).first);
            await r.settle(t);
            await r.settle(t);
            check(label, texts(t, await shoot(t), page));
            // Glass lets the most through of what Denial has.
            if (mode == ShellTransparencyMode.glass) await buttons(label);
            if (label != 'Test chat') {
              await t.sendKeyEvent(LogicalKeyboardKey.escape);
              await r.settle(t);
              await r.settle(t);
            }
          }
          expect(low, isEmpty);
          await done(t);
        });
      }
    }
  });

  group('Corners and outline', () {
    for (final dpr in [1.0, 1.5, 2.0]) {
      for (final dark in [true, false]) {
        testWidgets('scale $dpr, ${dark ? 'dark' : 'light'}', (t) async {
          await show(t, dark: dark, dpr: dpr, behind: Colors.teal);
          final p = await shoot(t);
          final context = t.element(find.byType(HeaderCard));
          final look = SidebarLook.of(context);
          expect(look.dpr, dpr);
          int px(double v) {
            final n = v * dpr;
            expect(n, closeTo(n.roundToDouble(), 1e-6), reason: 'whole pixels');
            return n.round();
          }

          final panel = t.getRect(find.byType(SidebarPanel));
          final (l, u) = (px(panel.left), px(panel.top));
          final (right, down) = (px(panel.right) - 1, px(panel.bottom) - 1);
          final radius = px(look.r(19));
          final far = <String>[];
          List<double> parts(Color c) => [c.r, c.g, c.b];
          final middle = u + (down - u) ~/ 2;
          final outside = p.at(l - 1, middle);
          final line = p.at(l, middle);
          final inside = p.at(l + 1, middle);
          final tones = [outside, line, inside].map(parts).toList();
          final low = [
            for (var i = 0; i < 3; i++) tones.map((c) => c[i]).reduce(math.min),
          ];
          final high = [
            for (var i = 0; i < 3; i++) tones.map((c) => c[i]).reduce(math.max),
          ];
          // A smooth edge is made of four samples in a pixel, which do not lie
          // the same way in a mirror. So one of them may differ, not more.
          void same(Color a, Color b, String what, {double samples = 0}) {
            final (one, two) = (parts(a), parts(b));
            for (var i = 0; i < 3; i++) {
              final near = 3 / 255 + (high[i] - low[i]) * samples / 4;
              if ((one[i] - two[i]).abs() > near) far.add('$what: $a $b');
            }
          }

          // No fringe: only mixes of what is outside, the outline and inside.
          void clean(Color c, String what) {
            for (final (i, v) in parts(c).indexed) {
              if (v < low[i] - 3 / 255 || v > high[i] + 3 / 255) {
                far.add('$what: $c');
              }
            }
          }

          // The curve and what is outside of it; the cards are further in.
          final margin = (4 * dpr).floor();
          for (var y = 0; y < radius; y++) {
            for (var x = 0; x < radius; x++) {
              final off = Offset(radius - x - 0.5, radius - y - 0.5).distance;
              if (off < radius - margin) continue;
              final one = p.at(l + x, u + y);
              for (final (what, other) in [
                ('diagonal', p.at(l + y, u + x)),
                ('top right', p.at(right - x, u + y)),
                ('bottom left', p.at(l + x, down - y)),
                ('bottom right', p.at(right - x, down - y)),
              ]) {
                same(one, other, '$what $x $y', samples: 1);
                clean(other, '$what $x $y');
              }
              clean(one, 'top left $x $y');
            }
          }
          expect(far, isEmpty);

          // Outside, the outline, and then one even color.
          expect(outside, p.at(l - 2, middle));
          expect(line, isNot(anyOf(outside, inside)));
          expect(p.at(l + 2, middle), inside, reason: 'one device pixel');
          same(p.at(right, middle), line, 'right outline');
          same(p.at(right - 1, middle), inside, 'inside at the right');
          expect(far, isEmpty);
          await done(t);
        });
      }
    }
    testWidgets('Glass has the outline of the system only', (t) async {
      await show(t, mode: ShellTransparencyMode.glass);
      final look = SidebarLook.of(t.element(find.byType(HeaderCard)));
      expect(look.hairline, isNull);
      await done(t);
    });
  });

  group('Transparency', () {
    for (final mode in ShellTransparencyMode.values) {
      testWidgets('${mode.name}: system, saved, reset', (t) async {
        final c = await show(t, mode: mode);
        final context = t.element(find.byType(HeaderCard));
        SidebarLook look() => SidebarLook.of(context);
        final system = ShellTheme.of(context).effectivePanelOpacity;
        final glass = mode == ShellTransparencyMode.glass;
        expect(
          system,
          glass
              ? const ShellGlassConfiguration().opacity
              : const ShellAppearanceSettings().panelOpacity,
        );
        final saved = c.read(shellSettingsProvider.notifier);
        double? own() => ownTransparency(c.read(shellSettingsProvider));
        Object? kept() =>
            c.read(shellSettingsProvider).plugins.values[transparency.id];
        // A new user has nothing saved.
        expect((kept(), own()), (null, null));
        expect(look().panelOpacity, system);
        // What the user chose earlier still counts.
        saved.setPluginOption(transparency.id, 28.0);
        await r.settle(t);
        expect(own(), 28);
        expect(look().panelOpacity, closeTo(0.72, 1e-9));
        await t.tap(base.pressable('Sidebar preferences'));
        await r.settle(t);
        expect(find.text('System'), findsNothing);
        await t.tap(base.pressable('Reset'));
        await r.settle(t);
        await t.tap(base.pressable('Reset'));
        await r.settle(t);
        expect((kept(), own()), ('', null));
        expect(look().panelOpacity, system);
        expect(find.text('System'), findsOneWidget);
        await done(t);
      });
    }
  });

  group('Text at 160%', () {
    for (final height in [600.0, 720.0, 960.0]) {
      for (final dark in [true, false]) {
        testWidgets('$height, ${dark ? 'dark' : 'light'}', (t) async {
          await show(
            t,
            dark: dark,
            dpr: 1.5,
            textScale: 1.6,
            screen: Size(520, height),
          );
          expect(t.takeException(), isNull);
          // Details, "Bluetooth" and a long profile name are shortened at this
          // size; the tooltip has the whole text.
          final name = t.renderObject<RenderParagraph>(
            find.text('Ethernet').first,
          );
          expect(name.didExceedMaxLines, false);
          expect(base.hint('Ethernet, Wi-Fi also on'), findsWidgets);
          for (final screen in ['Ethernet', 'Sidebar preferences']) {
            await t.tap(starts(screen).first);
            await r.settle(t);
            await r.settle(t);
            expect(t.takeException(), isNull, reason: screen);
            await t.sendKeyEvent(LogicalKeyboardKey.escape);
            await r.settle(t);
            await r.settle(t);
          }
          await done(t);
        });
      }
    }
  });
}
