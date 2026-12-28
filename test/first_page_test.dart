// SPDX-License-Identifier: GPL-3.0-only
// The first page as the host shows it: the slide, the keyboard, the screens
// over the page, the banner picker, transparency and blur. Pictures and names
// are made up here.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/materials.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/banner_picker.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/header.dart';
import 'package:licorice_nook_bar/look.dart';
import 'package:licorice_nook_bar/power.dart';
import 'package:licorice_nook_bar/preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

/// A busy wallpaper, so that transparency and blur have something to show.
class Backdrop extends CustomPainter {
  const Backdrop(this.dark, this.bar);
  final bool dark;
  final double bar;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xff203a5c), Color(0xffb0603a)]
              : const [Color(0xffa8d0f0), Color(0xffffd9a0)],
        ).createShader(Offset.zero & size),
    );
    final line = Paint()
      ..color = dark ? Colors.white : Colors.black
      ..strokeWidth = 3;
    for (var x = -size.height; x < size.width; x += 60) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
    }
    canvas.drawRect(
      Offset.zero & Size(size.width, bar),
      Paint()..color = dark ? const Color(0xff101418) : const Color(0xfff4f4f4),
    );
  }

  @override
  bool shouldRepaint(Backdrop old) => false;
}

/// The view as the host places it on one monitor of [size].
Future<ProviderContainer> show(
  WidgetTester t, {
  Size size = const Size(520, 960),
  double bar = 0,
  double dpr = 1.5,
  double textScale = 1,
  bool dark = true,
  bool still = false,
  ShellTransparencyMode mode = ShellTransparencyMode.blur,
  RuntimePaths? paths,
  Future<Duration?> Function()? uptime,
  Stream<ShellSurfaceEnvironment> events = const Stream.empty(),
  bool filled = false,
  bool populated = false,
  bool chip = false,
  List<DesktopNotification>? messages,
  r.Services? services,
  CaptureWorld? capture,
  DateTime Function()? clock,
  List<Override> overrides = const [],
}) async {
  final displays = r.screenLayout(size, scale: dpr, bar: bar);
  final c = r.container(
    displays: displays,
    paths: paths,
    uptime: uptime,
    capture: capture,
    network: filled ? everyday.network : null,
    bluetooth: filled ? everyday.bluetooth : null,
    messages: messages ?? (filled ? everyday.messages : null),
    populated: populated,
    clock: clock ?? (filled ? () => DateTime(2030, 1, 1, 12) : DateTime.now),
    overrides: overrides,
  );
  addTearDown(c.dispose);
  addTearDown(sidebar.close);
  t.view.devicePixelRatio = dpr;
  t.view.physicalSize = size * dpr;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: ShellTheme(
        data: ShellThemeData(
          colors: dark ? ShellColorScheme.dark : ShellColorScheme.light,
          transparencyMode: mode,
          // What a new Denial has, as the host passes it.
          panelOpacity: const ShellAppearanceSettings().panelOpacity,
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              devicePixelRatio: dpr,
              textScaler: TextScaler.linear(textScale),
              disableAnimations: still,
            ),
            child: CustomPaint(
              painter: Backdrop(dark, bar),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (final view in [
                    SidebarView.new,
                    if (chip) RecordingView.new,
                  ])
                    view(
                      surface: ShellSurfaceContext(
                        environment: r.screenEnvironment(displays),
                        events: events,
                        services: services ?? r.Services(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  return c;
}

Object? saved(ProviderContainer c, String id) =>
    c.read(shellSettingsProvider).plugins.values[id];
void save(ProviderContainer c, String id, Object value) =>
    c.read(shellSettingsProvider.notifier).setPluginOption(id, value);
bool keyboard(ProviderContainer c) =>
    c.read(shellInteractionRegistryProvider).capturesKeyboard;

/// The margin of 5 on whole device pixels at scale 1.5.
const edge = 16 / 3;
double left(WidgetTester t) => t.getRect(find.byType(SidebarPanel)).left;

Future<void> writePicture(String path, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(color, BlendMode.src)
    ..drawCircle(const Offset(200, 60), 50, Paint()..color = Colors.white);
  final image = await recorder.endRecording().toImage(400, 120);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File(path).writeAsBytes(bytes!.buffer.asUint8List());
}

/// Lets real file reads and picture decoding finish.
Future<void> load(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  setUpAll(base.loadReviewFonts);
  tearDown(() => sidebar.close());

  group('Slide', () {
    testWidgets('Comes in from the left, leaves, and then is gone', (t) async {
      final c = await show(t);
      sidebar.open(1, byEdge: true);
      await t.pump();
      expect(left(t), closeTo(edge - 460, 0.01));
      final seen = <double>[left(t)];
      for (var i = 0; i < 9; i++) {
        await t.pump(const Duration(milliseconds: 30));
        seen.add(left(t));
      }
      expect(seen, [...seen]..sort(), reason: 'only moves to the right');
      expect(seen.last, closeTo(edge, 1e-9));
      sidebar.close();
      await t.pump();
      expect(
        c.read(shellInteractionRegistryProvider).childRegionsAboveWindows,
        isEmpty,
        reason: 'the windows have the mouse back at once',
      );
      await t.pump(const Duration(milliseconds: 200));
      expect(left(t), lessThan(edge));
      await t.pump(const Duration(milliseconds: 41));
      await t.pump();
      expect(find.byType(SidebarPanel), findsNothing);
      expect(t.binding.hasScheduledFrame, false);
    });
    testWidgets('Turning around does not jump', (t) async {
      await show(t);
      sidebar.open(1);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final before = left(t);
      expect(before, inExclusiveRange(edge - 460, edge));
      sidebar.close();
      await t.pump();
      expect(left(t), closeTo(before, 0.01));
      await t.pump(const Duration(milliseconds: 120));
      final leaving = left(t);
      sidebar.open(1);
      await t.pump();
      expect(left(t), closeTo(leaving, 0.01));
      await r.settle(t);
      expect(left(t), closeTo(edge, 1e-9));
    });
    testWidgets('Reduced motion fades in place', (t) async {
      await show(t, still: true);
      sidebar.open(1);
      await t.pump();
      expect(left(t), closeTo(edge, 1e-9));
      await t.pump(const Duration(milliseconds: 101));
      sidebar.close();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(left(t), closeTo(edge, 1e-9));
      await t.pump(const Duration(milliseconds: 51));
      await t.pump();
      expect(find.byType(SidebarPanel), findsNothing);
    });
    testWidgets('A lock takes the panel away at once', (t) async {
      final events = StreamController<ShellSurfaceEnvironment>.broadcast(
        sync: true,
      );
      addTearDown(events.close);
      await show(t, events: events.stream);
      sidebar.open(1);
      await r.settle(t);
      events.add(
        r.screenEnvironment(
          r.screenLayout(const Size(520, 960), scale: 1.5),
          locked: true,
        ),
      );
      await t.pump();
      expect(find.byType(SidebarPanel), findsNothing);
    });
  });

  group('Keyboard', () {
    testWidgets('The edge leaves it alone until a press; a shortcut takes it', (
      t,
    ) async {
      final c = await show(t);
      sidebar.open(1, byEdge: true);
      await r.settle(t);
      expect(keyboard(c), false);
      await t.tapAt(t.getCenter(find.byType(UptimeText)));
      await t.pump();
      expect(keyboard(c), true);
      sidebar.close();
      await r.settle(t);
      expect(keyboard(c), false);
      sidebar.open(1);
      await r.settle(t);
      expect(keyboard(c), true);
      final focused = FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<Pressable>();
      expect(focused?.label, 'Sidebar preferences');
    });
    testWidgets('Escape goes back one screen and the focus to its button', (
      t,
    ) async {
      await show(t);
      sidebar.open(1);
      await r.settle(t);
      String? focused() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<Pressable>()
          ?.label;
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.settle(t);
      expect(find.byType(PreferencesScreen), findsOneWidget);
      // Tab stays inside the screen, all the way around.
      final inside = <String>{};
      for (var i = 0; i < 30; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final node = FocusManager.instance.primaryFocus!.context!;
        expect(node.findAncestorWidgetOfExactType<ScreenOverlay>(), isNotNull);
        if (focused() case final label?) inside.add(label);
      }
      expect(inside, containsAll(['Change', 'Reset', 'Done']));
      while (focused() != 'Change') {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.settle(t);
      expect(find.byType(BannerPicker), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      expect(find.byType(PreferencesScreen), findsOneWidget);
      expect(find.byType(BannerPicker), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      expect(find.byType(PreferencesScreen), findsNothing);
      expect(focused(), 'Sidebar preferences');
      expect(sidebar.opened, true);
    });
  });

  testWidgets('A press beside a screen closes the screen, not the panel', (
    t,
  ) async {
    await show(t);
    sidebar.open(1);
    await r.settle(t);
    await t.tap(base.pressable('Power'));
    await r.settle(t);
    expect(find.byType(PowerScreen), findsOneWidget);
    expect(base.pressable('Denial Settings').hitTestable(), findsNothing);
    await t.tapAt(const Offset(40, 940));
    await r.settle(t);
    expect(find.byType(PowerScreen), findsNothing);
    expect(sidebar.opened, true);
  });

  testWidgets('The header has three round buttons of one size', (t) async {
    await show(t);
    sidebar.open(1);
    await r.settle(t);
    for (final label in ['Sidebar preferences', 'Denial Settings', 'Power']) {
      expect(t.getSize(base.pressable(label)), const Size(36, 36));
    }
    expect(find.text('Up 4h 4m'), findsOneWidget);
  });

  testWidgets('Hide in fullscreen is on the first page and is saved', (
    t,
  ) async {
    final c = await show(t);
    sidebar.open(1);
    await r.settle(t);
    final row = find.widgetWithText(SwitchRow, 'Hide in fullscreen');
    await t.ensureVisible(row);
    await r.settle(t);
    await t.tap(row);
    await t.pump();
    expect(saved(c, hideFullscreen.id), true);
    await t.tap(row);
    await t.pump();
    expect(saved(c, hideFullscreen.id), false);
  });

  group('Uptime', () {
    test('Reads and shortens the time since boot', () {
      expect(parseUptime('90061.50 1.0\n'), const Duration(seconds: 90061));
      for (final bad in ['', 'x', '-1 2', 'NaN 1', 'Infinity 2']) {
        expect(parseUptime(bad), null, reason: bad);
      }
      expect(uptimeLabel(const Duration(minutes: 7)), 'Up 7m');
      expect(uptimeLabel(const Duration(hours: 3, minutes: 5)), 'Up 3h 5m');
      expect(uptimeLabel(const Duration(days: 2, hours: 5)), 'Up 2d 5h');
    });
    testWidgets('Is read once a minute, and never while closed', (t) async {
      var reads = 0;
      await show(t, uptime: () async => Duration(minutes: ++reads));
      expect(reads, 0);
      sidebar.open(1);
      await r.settle(t);
      expect(reads, 1);
      await t.pump(const Duration(minutes: 1));
      await t.pump();
      expect(find.text('Up 2m'), findsOneWidget);
      sidebar.close();
      await r.settle(t);
      await t.pump(const Duration(minutes: 5));
      expect(reads, 2);
    });
  });

  group('Transparency and blur', () {
    testWidgets('Follow the saved values and Denial\'s own switch', (t) async {
      final c = await show(t);
      ShellBackdropBlur glass() => t.widget(
        find.descendant(
          of: find.byType(SidebarPanel),
          matching: find.byType(ShellBackdropBlur),
        ),
      );
      SidebarLook look() => SidebarLook.of(t.element(find.byType(HeaderCard)));
      sidebar.open(1);
      await r.settle(t);
      expect(glass().strength, 1);
      expect(look().panelOpacity, closeTo(0.5, 1e-9));
      save(c, blur.id, 40.0);
      save(c, transparency.id, 0.0);
      await t.pump();
      expect(glass().strength, 0.4);
      expect(look().panelOpacity, 1);
      expect(look().cardOpacity, 1);
    });
    testWidgets('Preferences say so when Denial has blur off', (t) async {
      final c = await show(t, mode: ShellTransparencyMode.off);
      sidebar.open(1);
      await r.settle(t);
      await t.tap(base.pressable('Sidebar preferences'));
      await r.settle(t);
      expect(find.text('Off in Denial'), findsOneWidget);
      final sliders = t.widgetList<LevelSlider>(
        find.descendant(
          of: find.byType(PreferencesScreen),
          matching: find.byType(LevelSlider),
        ),
      );
      expect(sliders.map((s) => s.onChanged != null), [true, false]);
      sliders.first.onChanged!(41.2 / sliders.first.max);
      expect(saved(c, transparency.id), 41.0);
    });
    testWidgets('Text on a card stays readable at every setting', (t) async {
      for (final dark in [true, false]) {
        await show(t, dark: dark);
        sidebar.open(1);
        await r.settle(t);
        final context = t.element(find.byType(HeaderCard));
        final shell = ShellTheme.of(context);
        final plain = context.applicationTheme.materialTheme.colorScheme;
        final scheme = SidebarLook.of(context).colors;
        for (var see = transparency.min; see <= transparency.max; see++) {
          for (final soft in [0.0, 100.0]) {
            final look = SidebarLook.from(
              shell,
              plain,
              dpr: 1.5,
              transparency: see,
              blur: soft,
            );
            // The worst wallpaper: plain black or plain white.
            for (final behind in [Colors.black, Colors.white]) {
              final card = Color.alphaBlend(
                look.card,
                Color.alphaBlend(look.panel, behind),
              );
              for (final text in [scheme.onSurface, scheme.onSurfaceVariant]) {
                expect(
                  contrast(text, card),
                  greaterThanOrEqualTo(4.5),
                  reason: '$see% blur $soft $behind',
                );
              }
            }
          }
        }
        sidebar.close();
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('Reset asks first, and keeps the name, the photo and the rest', (
    t,
  ) async {
    final c = await show(t);
    final before = <String, Object>{
      transparency.id: 50.0,
      blur.id: 10.0,
      banner.id: '/nonexistent/picture.png',
      edgeOpens.id: false,
      hideFullscreen.id: true,
      onlineLyrics.id: true,
      profileName.id: 'Someone',
      avatar.id: '/nonexistent/photo.png',
      'other_plugin.value': 7,
    };
    before.forEach((id, value) => save(c, id, value));
    sidebar.open(1);
    await r.settle(t);
    await t.tap(base.pressable('Sidebar preferences'));
    await r.settle(t);
    await t.tap(base.pressable('Reset'));
    await r.settle(t);
    await t.tap(base.pressable('Cancel'));
    await r.settle(t);
    before.forEach((id, value) => expect(saved(c, id), value));
    await t.tap(base.pressable('Reset'));
    await r.settle(t);
    await t.tap(base.pressable('Reset'));
    await r.settle(t);
    expect(ownTransparency(c.read(shellSettingsProvider)), isNull);
    expect(saved(c, blur.id), 100);
    expect(saved(c, banner.id), '');
    expect(saved(c, edgeOpens.id), true);
    expect(saved(c, hideFullscreen.id), false);
    expect(saved(c, onlineLyrics.id), false);
    expect(saved(c, profileName.id), 'Someone');
    expect(saved(c, avatar.id), '/nonexistent/photo.png');
    expect(saved(c, 'other_plugin.value'), 7);
  });

  group('Banner', () {
    test('Finds the pictures folder like other desktop programs', () {
      final paths = RuntimePaths(environment: const {'HOME': '/home/someone'});
      String at(String text) => picturesDirectory(paths, text);
      expect(at(''), '/home/someone/Pictures');
      expect(
        at('# x\nXDG_PICTURES_DIR="\$HOME/Imagens"\n'),
        '/home/someone/Imagens',
      );
      expect(at('XDG_PICTURES_DIR="/data/pics"'), '/data/pics');
      expect(at('XDG_PICTURES_DIR="\$HOME/"'), '/home/someone/Pictures');
      expect(at('XDG_PICTURES_DIR="relative"'), '/home/someone/Pictures');
    });
    testWidgets('Lists both folders, refuses a broken file, saves a choice', (
      t,
    ) async {
      final home = Directory.systemTemp.createTempSync('sidebar-banner');
      addTearDown(() => home.deleteSync(recursive: true));
      final pictures = Directory('${home.path}/Pictures')..createSync();
      await t.runAsync(() async {
        await writePicture('${pictures.path}/lake.png', Colors.teal);
        await File('${pictures.path}/broken.png').writeAsString('not a png');
        await File('${pictures.path}/notes.txt').writeAsString('text');
      });
      final c = await show(
        t,
        paths: RuntimePaths(environment: {'HOME': home.path}),
      );
      sidebar.open(1);
      await r.settle(t);
      Future<void> openPicker() async {
        await t.tapAt(
          t.getCenter(base.pressable('Choose a banner')) - const Offset(100, 0),
        );
        await r.settle(t);
        await load(t);
      }

      // The player behind has a Next too.
      final next = find.descendant(
        of: find.byType(BannerPicker),
        matching: base.pressable('Next'),
      );
      await openPicker();
      expect(base.pressable('lake.png, picture'), findsOneWidget);
      expect(base.pressable('notes.txt'), findsNothing);
      expect(find.text('Nothing selected'), findsOneWidget);
      expect(
        t.widget<Pressable>(base.pressable("broken.png, can't open")).onTap,
        null,
        reason: 'a file that is not a picture cannot be chosen',
      );
      expect(t.widget<Pressable>(next).onTap, null);
      expect(t.widget<Pressable>(base.pressable('Remove')).onTap, null);

      await t.tap(base.pressable('lake.png, picture'));
      await t.pump();
      expect(saved(c, banner.id), null, reason: 'nothing before the button');
      await load(t);
      await t.tap(next);
      await load(t);
      expect(saved(c, banner.id), null, reason: 'nothing before the button');
      await t.tap(base.pressable('Use banner'));
      await load(t);
      await r.settle(t);
      expect(saved(c, banner.id), '${pictures.path}/lake.png');
      expect(find.byType(BannerPicker), findsNothing);

      await openPicker();
      await t.tap(base.pressable('Wallpapers'));
      await t.pump();
      await load(t);
      // This home has no such folder.
      expect(
        find.textContaining(RegExp(r'^The folder ".+" does not exist\.')),
        findsOneWidget,
      );
      await t.tap(base.pressable('Cancel'));
      await r.settle(t);
      expect(saved(c, banner.id), '${pictures.path}/lake.png');

      await openPicker();
      await t.tap(base.pressable('Remove'));
      await r.settle(t);
      expect(saved(c, banner.id), '');
      expect(t.takeException(), null);
    });
    testWidgets('A file that is gone shows the wallpaper or a plain color', (
      t,
    ) async {
      final c = await show(t);
      save(c, banner.id, '/nonexistent/gone.png');
      sidebar.open(1);
      await r.settle(t);
      await load(t);
      expect(t.takeException(), null);
      expect(base.pressable('Choose a banner'), findsOneWidget);
    });
  });

  group('Captures', () {
    for (final (name, size, bar, dark, text, screen) in [
      ('dark-960', const Size(520, 960), 0.0, true, 1.0, null),
      ('light-960-bar', const Size(520, 960), 32.0, false, 1.0, null),
      ('dark-720', const Size(520, 720), 0.0, true, 1.0, null),
      ('light-600', const Size(520, 600), 0.0, false, 1.0, null),
      ('dark-960-large-text', const Size(520, 960), 0.0, true, 1.6, null),
      (
        'dark-preferences',
        const Size(520, 960),
        0.0,
        true,
        1.0,
        'Sidebar preferences',
      ),
      ('light-power', const Size(520, 960), 0.0, false, 1.0, 'Power'),
      (
        'light-banner',
        const Size(520, 960),
        0.0,
        false,
        1.0,
        'Choose a banner',
      ),
    ]) {
      testWidgets(name, (t) async {
        final home = Directory.systemTemp.createTempSync('sidebar-capture');
        addTearDown(() => home.deleteSync(recursive: true));
        final pictures = Directory('${home.path}/Pictures')..createSync();
        await t.runAsync(() async {
          for (final (i, color) in [
            Colors.teal,
            Colors.indigo,
            Colors.brown,
          ].indexed) {
            await writePicture('${pictures.path}/picture-${i + 1}.png', color);
          }
        });
        final c = await show(
          t,
          size: size,
          bar: bar,
          dark: dark,
          textScale: text,
          paths: RuntimePaths(environment: {'HOME': home.path}),
          filled: true,
        );
        save(c, banner.id, '${pictures.path}/picture-1.png');
        save(c, profileName.id, 'Test person');
        sidebar.open(1, byEdge: true);
        await r.settle(t);
        final panel = t.getRect(find.byType(SidebarPanel));
        expect(panel.top, closeTo(bar + edge, 1e-9));
        expect(panel.bottom, closeTo(size.height - edge, 1e-9));
        expect(panel.width, closeTo(450, 1e-9));
        if (screen != null) {
          // The page under a screen reads nothing more.
          await load(t);
          await t.tapAt(
            t.getCenter(base.pressable(screen)) - const Offset(10, 0),
          );
          await r.settle(t);
        }
        await load(t);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/first-page-$name.png'),
        );
        expect(t.takeException(), null);
      });
    }
  });
}
