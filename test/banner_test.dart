// SPDX-License-Identifier: GPL-3.0-only
// The banner on the page and in the picker. Videos come from a fake here; the
// real process has its own tests.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/applications.dart';
import 'package:licorice_nook_bar/banner.dart';
import 'package:licorice_nook_bar/banner_fit.dart';
import 'package:licorice_nook_bar/banner_media.dart';
import 'package:licorice_nook_bar/banner_picker.dart';
import 'package:licorice_nook_bar/banner_video.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/smooth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'first_page_test.dart' as page;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

/// Plays when told to. All that were made are in [all].
class Decoder implements BannerDecoder {
  Decoder(this.world) {
    world.all.add(this);
  }
  final World world;
  bool closed = false, playing = false;
  int frames = 0;
  FrameSize? size;
  Future<void> Function(Uint8List)? onFrame;
  void Function()? onFailed;

  void check() {
    if (world.problem case final p?) throw BannerException(p);
  }

  @override
  Future<VideoInfo> probe(String path) async {
    check();
    return VideoInfo(world.width, world.height, const Duration(seconds: 48));
  }

  @override
  Future<Uint8List> frame(String path, FrameSize size) async {
    frames++;
    await world.slow?.future;
    check();
    return world.pixels(size, 0);
  }

  @override
  void play(
    String path,
    FrameSize size, {
    required Future<void> Function(Uint8List pixels) onFrame,
    required void Function() onFailed,
  }) {
    playing = true;
    this.size = size;
    this.onFrame = onFrame;
    this.onFailed = onFailed;
  }

  @override
  void close() {
    closed = true;
    playing = false;
  }
}

class World {
  final all = <Decoder>[];
  BannerProblem? problem;
  Completer<void>? slow;
  int width = 1280, height = 720;
  Iterable<Decoder> get playing => all.where((d) => d.playing);

  /// Hills of a kind, so that a crop can be seen.
  Uint8List pixels(FrameSize size, int time) {
    final result = Uint8List(size.bytes);
    for (var y = 0; y < size.height; y++) {
      for (var x = 0; x < size.width; x++) {
        final i = (y * size.width + x) * 4;
        final band = y * 8 ~/ size.height;
        result[i] = 60 + band * 20;
        result[i + 1] = 40 + (x * 90 ~/ size.width);
        result[i + 2] = 110 - band * 10 + time;
        result[i + 3] = 255;
      }
    }
    return result;
  }
}

void main() {
  setUpAll(base.loadReviewFonts);
  late Directory home;
  late World world;
  setUp(() {
    home = Directory.systemTemp.createTempSync('sidebar-banner');
    Directory('${home.path}/Pictures').createSync();
    Directory('${home.path}/Videos').createSync();
    world = World();
  });
  tearDown(() {
    sidebar.close();
    home.deleteSync(recursive: true);
  });

  RuntimePaths paths() => RuntimePaths(environment: {'HOME': home.path});
  Directory frames() =>
      Directory('${home.path}/.cache/denial/licorice_nook_bar/banner');
  List<String> savedFrames() => frames().existsSync()
      ? [for (final f in frames().listSync()) f.path]
      : const [];

  String video(String name, {String folder = 'Videos'}) {
    final file = File('${home.path}/$folder/$name')
      ..writeAsBytesSync([0, 0, 0, 24, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
    return file.path;
  }

  /// Two frames of 100 ms, or one.
  Future<String> gif(
    WidgetTester t,
    String name, {
    bool moves = true,
    String size = '640x360',
  }) async {
    final path = '${home.path}/Pictures/$name';
    await t.runAsync(
      () => Process.run('/usr/bin/ffmpeg', [
        '-v', 'error', '-nostdin', '-y', '-f', 'lavfi', '-i', //
        'testsrc2=s=$size:r=10', '-frames:v', moves ? '2' : '1', path,
      ]),
    );
    return path;
  }

  Future<ProviderContainer> show(
    WidgetTester t, {
    bool still = false,
    bool available = true,
    bool dark = true,
    double height = 960,
    double textScale = 1,
  }) async {
    final c = await page.show(
      t,
      paths: paths(),
      still: still,
      dark: dark,
      size: Size(520, height),
      textScale: textScale,
      clock: () => DateTime(2030, 1, 1, 12),
      overrides: [
        bannerDecoderProvider.overrideWithValue(() => Decoder(world)),
        videoAvailableProvider.overrideWith((_) async => available),
      ],
    );
    return c;
  }

  Future<void> load(WidgetTester t, [int step = 16]) async {
    for (var i = 0; i < 24; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
      await t.pump(Duration(milliseconds: step));
    }
  }

  Future<void> open(WidgetTester t) async {
    sidebar.open(1);
    await r.settle(t);
    await load(t);
  }

  Future<void> picker(WidgetTester t, [String? tab]) async {
    await t.tapAt(
      t.getCenter(base.pressable('Choose a banner')) - const Offset(100, 0),
    );
    await r.settle(t);
    await load(t);
    if (tab != null) {
      await t.tap(base.pressable(tab));
      await t.pump();
      await load(t);
    }
  }

  /// Denial cuts hard steps where something in a clip asks for its own layer.
  void smoothCuts(WidgetTester t, int atLeast) {
    final cuts = t.allRenderObjects.whereType<RenderSmoothClip>();
    expect(cuts.length, greaterThanOrEqualTo(atLeast));
    expect([
      for (final c in cuts)
        if (c.needsCompositing) '${c.size} ${c.debugCreator}',
    ], isEmpty);
  }

  /// A button of the picker while it is open: the player has a Next too.
  Finder button(String label) {
    final open = find.byType(BannerPicker);
    return open.evaluate().isEmpty
        ? base.pressable(label)
        : find.descendant(of: open, matching: base.pressable(label));
  }

  Future<void> press(WidgetTester t, String label) async {
    await t.ensureVisible(button(label));
    await t.tap(button(label));
    await t.pump();
    await load(t);
  }

  void set(ProviderContainer c, BannerChoice choice) {
    page.save(c, banner.id, choice.path);
    page.save(c, bannerStyle.id, choice.encode());
  }

  BannerChoice saved(ProviderContainer c) => BannerChoice.decode(
    page.saved(c, banner.id) as String? ?? '',
    page.saved(c, bannerStyle.id) as String? ?? '',
  );

  testWidgets('Every picture on the page has a smooth cut', (t) async {
    final path = '${home.path}/Pictures/a.png';
    await t.runAsync(() => page.writePicture(path, Colors.teal));
    final c = await page.show(t, paths: paths(), populated: true);
    page.save(c, avatar.id, path);
    set(c, BannerChoice(path: path));
    await open(t);
    smoothCuts(t, 3);
  });

  group('Video runs only', () {
    testWidgets('while the panel is fully open', (t) async {
      final c = await show(t);
      set(c, BannerChoice(path: video('a.mp4')));
      expect(world.all, isEmpty, reason: 'closed');
      sidebar.open(1);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await load(t, 1);
      expect(world.playing, isEmpty, reason: 'still sliding');
      await r.settle(t);
      await load(t);
      expect(world.playing.length, 1);
      expect(world.playing.single.size, const FrameSize(645, 363));
      sidebar.close();
      await t.pump();
      expect(world.playing, isEmpty, reason: 'at once, not after the slide');
      await r.settle(t);
      expect(world.all.every((d) => d.closed), true);
      await open(t);
      expect(world.playing.length, 1);
      await t.pumpWidget(const SizedBox());
      expect(world.all.every((d) => d.closed), true, reason: 'plugin gone');
    });

    testWidgets('while no screen covers the page', (t) async {
      final c = await show(t);
      set(c, BannerChoice(path: video('a.mp4')));
      await open(t);
      await t.tap(base.pressable('Power'));
      await t.pump();
      expect(world.playing, isEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      await load(t);
      expect(world.playing.length, 1);
    });

    testWidgets('for the banner that is chosen now', (t) async {
      final c = await show(t);
      set(c, BannerChoice(path: video('a.mp4')));
      await open(t);
      final first = world.playing.single;
      set(c, BannerChoice(path: video('b.mp4')));
      await t.pump();
      await load(t);
      expect(first.closed, true);
      expect(world.playing.length, 1);
      set(c, const BannerChoice());
      await t.pump();
      expect(world.playing, isEmpty);
    });

    testWidgets('with Play on and motion not reduced', (t) async {
      final c = await show(t, still: true);
      set(c, BannerChoice(path: video('a.mp4')));
      await open(t);
      expect(world.playing, isEmpty);
      expect(world.all.single.frames, 1, reason: 'one still frame');
      expect(find.byType(RawImage), findsWidgets);
      sidebar.close();
      await r.settle(t);
      final c2 = await show(t);
      set(c2, BannerChoice(path: video('a.mp4'), play: false));
      await open(t);
      expect(world.playing, isEmpty);
    });
  });

  testWidgets('Frames are shown, and the last stays when it stops', (t) async {
    final c = await show(t);
    set(c, BannerChoice(path: video('a.mp4')));
    await open(t);
    ui.Image? shown() => t
        .widgetList<RawImage>(
          find.descendant(
            of: find.byType(VideoPicture),
            matching: find.byType(RawImage),
          ),
        )
        .firstOrNull
        ?.image;
    final d = world.playing.single;
    expect(shown(), null);
    var done = false;
    unawaited(d.onFrame!(world.pixels(d.size!, 9)).then((_) => done = true));
    await load(t);
    expect(done, true);
    expect(shown()!.width, 645);
    await t.tap(base.pressable('Power'));
    await r.settle(t);
    expect(shown()!.width, 645);
    expect(t.takeException(), null);
  });

  group('Problems on the first page', () {
    testWidgets('A video that crashes says so until the picker was open', (
      t,
    ) async {
      final c = await show(t);
      set(c, BannerChoice(path: video('a.mp4')));
      await open(t);
      final label = base.pressable('Video unavailable. Choose a banner');
      expect(label, findsNothing);
      world.playing.single.onFailed!();
      await load(t);
      expect(label, findsOneWidget);
      expect(world.playing, isEmpty);
      expect(base.pressable('Power'), findsOneWidget, reason: 'panel works');
      await t.tap(label);
      await r.settle(t);
      await load(t);
      expect(find.byType(BannerPicker), findsOneWidget);
      await press(t, 'Cancel');
      await r.settle(t);
      expect(label, findsNothing);
      // The reason is another one, so it is said again.
      sidebar.close();
      await r.settle(t);
      File(saved(c).path).deleteSync();
      await open(t);
      expect(
        base.pressable('Banner not found. Choose a banner'),
        findsOneWidget,
      );
      expect(t.takeException(), null);
    });

    testWidgets('Without ffmpeg the saved frame stays', (t) async {
      world.problem = BannerProblem.unavailable;
      final frame = '${home.path}/frame.png';
      await t.runAsync(() => page.writePicture(frame, Colors.teal));
      final c = await show(t);
      set(c, BannerChoice(path: video('a.mp4'), frame: frame));
      await open(t);
      expect(find.text('Video unavailable'), findsOneWidget);
      expect(
        t
            .widgetList<Image>(find.byType(Image))
            .any((i) => i.image is FileImage),
        true,
      );
    });

    testWidgets('A file that Flutter cannot read is no picture', (t) async {
      final path = '${home.path}/Pictures/bad.png';
      File(path)
          .writeAsBytesSync([0x89, 0x50, 0x4e, 0x47, ...List.filled(40, 1)]);
      final c = await show(t);
      set(c, BannerChoice(path: path));
      await open(t);
      expect(find.text("Can't open banner"), findsOneWidget);
      expect(t.takeException(), null);
    });
  });

  group('GIF', () {
    testWidgets('Moves on the page, and stops under a screen', (t) async {
      final path = await gif(t, 'moves.gif');
      final c = await show(t);
      set(c, BannerChoice(path: path));
      await open(t);
      bool ticks() => TickerMode.valuesOf(
        t.element(
          find.descendant(
            of: find.byType(BannerImage),
            matching: find.byType(RawImage),
          ),
        ),
      ).enabled;
      expect(ticks(), true);
      await t.tap(base.pressable('Power'));
      await t.pump();
      expect(ticks(), false);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.settle(t);
      set(c, BannerChoice(path: path, play: false));
      await t.pump();
      expect(ticks(), false);
      expect(world.all, isEmpty, reason: 'no process for a GIF');
      sidebar.close();
      await r.settle(t);
    });

    testWidgets('Of one frame counts as a picture', (t) async {
      await gif(t, 'one.gif', moves: false);
      await gif(t, 'two.gif');
      await show(t);
      await open(t);
      await picker(t);
      expect(base.pressable('one.gif, picture'), findsOneWidget);
      expect(base.pressable('two.gif, animated GIF'), findsOneWidget);
      await press(t, 'two.gif, animated GIF');
      expect(find.text('two.gif • GIF, 640 x 360'), findsOneWidget);
    });
  });

  group('Too large to animate', () {
    ui.Image shown(WidgetTester t, [int nth = 0]) => t
        .widget<RawImage>(
          find
              .descendant(
                of: find.byType(BannerImage),
                matching: find.byType(RawImage),
              )
              .at(nth),
        )
        .image!;

    final rows = find.descendant(
      of: find.byType(BannerFitScreen),
      matching: find.byType(SwitchRow),
    );

    test('Starts one pixel above 1920 x 1080', () {
      expect(tooLargeToAnimate(1920, 1080), false);
      expect(tooLargeToAnimate(1080, 1920), false);
      expect(tooLargeToAnimate(2073601, 1), true);
      expect(tooLargeToAnimate(1921, 1080), true);
    });

    // The path is set as Denial Settings does it, without the picker.
    for (final (name, size, still) in [
      ('exact.gif', '1920x1080', false),
      ('above.gif', '1922x1080', true),
      ('above.webp', '1080x1922', true),
    ]) {
      testWidgets('On the page: $name of $size', (t) async {
        final path = await gif(t, name, size: size);
        final c = await show(t);
        page.save(c, banner.id, path);
        await open(t);
        final first = shown(t);
        final seen = <ui.Image>{first};
        for (var i = 0; i < 6; i++) {
          await load(t);
          seen.add(shown(t));
        }
        expect(seen.length, still ? 1 : greaterThan(1));
        expect(first.width, still ? lessThan(700) : 1920);
        expect(find.byType(BannerImage), findsOneWidget);
        sidebar.close();
        await r.settle(t);
      });
    }

    testWidgets('Fit banner says why, and keeps the choice to play', (t) async {
      final path = await gif(t, 'above.gif', size: '1922x1080');
      final c = await show(t);
      await open(t);
      await picker(t);
      await press(t, 'above.gif, animated GIF');
      await press(t, 'Next');
      expect(
        find.text('Too large to animate. Shows the first frame.'),
        findsOneWidget,
      );
      final row = t.widget<SwitchRow>(rows);
      expect(
        (row.label, row.value, row.onChanged),
        ('Play animation', false, null),
      );
      for (final i in [0, 1]) {
        expect(shown(t, i).width, lessThan(700));
      }
      await press(t, 'Use banner');
      expect((saved(c).path, saved(c).play), (path, true));
      expect(shown(t).width, lessThan(700));
    });

    testWidgets('One frame stays an ordinary picture', (t) async {
      await gif(t, 'one.gif', size: '1922x1080', moves: false);
      await show(t);
      await open(t);
      await picker(t);
      await press(t, 'one.gif, picture');
      expect(find.text('one.gif • Picture, 1922 x 1080'), findsOneWidget);
      await press(t, 'Next');
      expect(rows, findsNothing);
      expect(find.textContaining('Too large'), findsNothing);
    });

    testWidgets('The picker keeps small pictures, and refuses absurd ones', (
      t,
    ) async {
      final path = await gif(t, 'above.gif', size: '1922x1080');
      final absurd = await gif(t, 'absurd.gif', size: '16400x16');
      // A plain picture is no different, though it never moves.
      final plain = await gif(t, 'absurd.png', size: '16400x16', moves: false);
      await t.runAsync(() async {
        final asset = await inspectBanner(path, Decoder(world));
        expect((asset.kind, asset.tooLarge), (BannerKind.gif, true));
        expect((asset.width, asset.height), (1922, 1080));
        expect(asset.still.width, lessThanOrEqualTo(368));
        asset.still.dispose();
        for (final read in [
          () => inspectBanner(absurd, Decoder(world)),
          () => readBannerFile(absurd),
          () => readBannerFile(plain),
        ]) {
          await expectLater(
            read(),
            throwsA(
              isA<BannerException>().having(
                (e) => e.problem,
                'problem',
                BannerProblem.broken,
              ),
            ),
          );
        }
      });
    });
  });

  testWidgets('An absurd plain picture typed as a path is refused', (t) async {
    final c = await show(t);
    for (final (name, size, works) in [
      ('absurd.png', '16400x16', false),
      ('absurd.jpg', '16400x16', false),
      ('absurd.bmp', '16400x16', false),
      ('fits.png', '16384x16', true),
    ]) {
      set(c, BannerChoice(path: await gif(t, name, size: size, moves: false)));
      await open(t);
      await load(t);
      expect(
        find.text("Can't open banner"),
        works ? findsNothing : findsOneWidget,
        reason: name,
      );
      sidebar.close();
      await r.settle(t);
    }
  });

  group('Picker', () {
    testWidgets('Saves a video with its first frame only at the end', (
      t,
    ) async {
      final path = video('harbor.mp4');
      final c = await show(t);
      await open(t);
      await picker(t, 'Videos');
      const label = 'harbor.mp4, video, 48 seconds';
      expect(find.text('0:48'), findsOneWidget);
      await press(t, label);
      expect(find.text('harbor.mp4 • Video, 1280 x 720, 0:48'), findsOneWidget);
      await press(t, 'Next');
      expect(find.text('Fit banner'), findsOneWidget);
      expect(world.playing.length, 1, reason: 'one for both previews');
      expect(page.saved(c, banner.id), null);
      expect(savedFrames(), isEmpty);
      await press(t, 'Stretch');
      await press(t, 'Use banner');
      await r.settle(t);
      await load(t);
      final choice = saved(c);
      expect(choice.path, path);
      expect(choice.fit, BannerFit.stretch);
      expect(savedFrames(), [choice.frame]);
      expect(find.byType(BannerPicker), findsNothing);
      expect(world.playing.length, 1, reason: 'only the page now');

      // Another banner takes the frame away; a file beside it stays.
      final other = File('${frames().path}/mine.png')..writeAsStringSync('x');
      await picker(t);
      await press(t, 'Remove');
      await r.settle(t);
      await load(t);
      expect(page.saved(c, banner.id), '');
      expect(savedFrames(), [other.path]);
    });

    testWidgets('Cancel, Escape and closing discard everything', (t) async {
      video('harbor.mp4');
      final c = await show(t);
      for (final leave in ['Cancel', 'Escape', 'close']) {
        await open(t);
        await picker(t, 'Videos');
        await press(t, 'harbor.mp4, video, 48 seconds');
        await press(t, 'Next');
        await press(t, 'Fit');
        switch (leave) {
          case 'Cancel':
            await press(t, 'Cancel');
          case 'Escape':
            await t.sendKeyEvent(LogicalKeyboardKey.escape);
          default:
            sidebar.close();
        }
        await r.settle(t);
        expect(page.saved(c, banner.id), null, reason: leave);
        expect(world.all.every((d) => d.closed), true, reason: leave);
        expect(savedFrames(), isEmpty);
        sidebar.close();
        await r.settle(t);
      }
    });

    testWidgets('A slow or broken video never changes the banner', (t) async {
      video('harbor.mp4');
      final c = await show(t);
      await open(t);
      await picker(t, 'Videos');
      await press(t, 'harbor.mp4, video, 48 seconds');
      world.slow = Completer();
      await press(t, 'Next');
      expect(find.text('Opening video...'), findsOneWidget);
      expect(t.widget<Pressable>(button('Use banner')).onTap, null);
      expect(t.widget<Pressable>(button('Center')).onTap, null);
      world.problem = BannerProblem.broken;
      world.slow!.complete();
      await load(t);
      expect(
        find.text("Can't open harbor.mp4. Your current banner did not change."),
        findsOneWidget,
      );
      await press(t, 'Choose another');
      expect(find.text('Nothing selected'), findsOneWidget);
      expect(page.saved(c, banner.id), null);
    });

    testWidgets('A file that went away is named', (t) async {
      final path = video('harbor.mp4');
      await show(t);
      await open(t);
      await picker(t, 'Videos');
      await press(t, 'harbor.mp4, video, 48 seconds');
      File(path).deleteSync();
      await press(t, 'Next');
      expect(
        find.text('"harbor.mp4" was moved or deleted. Choose another file.'),
        findsOneWidget,
      );
      expect(find.text('Nothing selected'), findsOneWidget);
      expect(t.widget<Pressable>(button('Next')).onTap, null);
      expect(t.takeException(), null);
    });

    testWidgets('Without ffmpeg videos are dim and pictures work', (t) async {
      video('harbor.mp4', folder: 'Pictures');
      await t.runAsync(
        () => page.writePicture('${home.path}/Pictures/a.png', Colors.teal),
      );
      world.problem = BannerProblem.unavailable;
      await show(t, available: false);
      await open(t);
      await picker(t);
      expect(
        find.descendant(
          of: base.pressable("harbor.mp4, video, can't play on this system"),
          matching: find.byIcon(Icons.movie_outlined),
        ),
        findsOneWidget,
      );
      smoothCuts(t, 3);
      expect(
        find.text(
          "Videos can't play on this system. Pictures and GIFs still work.",
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<Pressable>(
              base.pressable("harbor.mp4, video, can't play on this system"),
            )
            .onTap,
        null,
      );
      await press(t, 'a.png, picture');
      expect(t.widget<Pressable>(button('Next')).onTap, isNotNull);
    });

    testWidgets('A large folder starts few files, two at a time', (t) async {
      for (var i = 0; i < 300; i++) {
        video('v${'$i'.padLeft(3, '0')}.mp4');
      }
      world.slow = Completer();
      await show(t);
      await open(t);
      await picker(t, 'Videos');
      expect(world.all.where((d) => d.frames > 0).length, 2);
      world.slow!.complete();
      await load(t);
      expect(world.all.length, lessThan(40));
      await press(t, 'Cancel');
      await r.settle(t);
      expect(world.all.every((d) => d.closed), true);
    });
  });

  group('Position', () {
    test('Is cropped on one axis for each height', () {
      expect(bannerCrop(16 / 9, 84)!.axis, Axis.vertical);
      expect(bannerCrop(16 / 9, 84)!.hidden, closeTo(157.9, 0.1));
      expect(bannerCrop(430 / 84, 84), null);
      expect(bannerCrop(7, 84)!.axis, Axis.horizontal);
      expect(bannerCrop(7, 48)!.axis, Axis.vertical);
      expect(bannerCrop(10, 48)!.axis, Axis.horizontal);
    });

    test('Belongs to its file, and survives nonsense', () {
      const a = BannerChoice(
        path: '/a',
        fit: BannerFit.fit,
        x: 0.25,
        y: 1,
        play: false,
        frame: '/f',
      );
      final back = BannerChoice.decode('/a', a.encode());
      expect(back.encode(), a.encode());
      expect(back.alignment, Alignment.center);
      expect(BannerChoice.decode('/b', a.encode()).fit, BannerFit.fill);
      expect(BannerChoice.decode('/b', a.encode()).frame, '');
      for (final text in ['', '[]', '{"path":"/a","x":9,"y":"n","fit":3}']) {
        final v = BannerChoice.decode('/a', text);
        expect(v.path, '/a');
        expect(v.y, 0.5);
        expect(v.x, inInclusiveRange(0, 1));
      }
      expect(
        const BannerChoice(path: '/a', y: 0).alignment,
        Alignment.topCenter,
      );
    });

    testWidgets('Moves by drag and key, and stays when Fit changes', (t) async {
      video('harbor.mp4');
      final c = await show(t);
      await open(t);
      await picker(t, 'Videos');
      await press(t, 'harbor.mp4, video, 48 seconds');
      await press(t, 'Next');
      expect(find.text('Drag the video up or down'), findsOneWidget);
      final area = find.byIcon(Icons.swap_vert);
      expect(area, findsOneWidget, reason: 'the short one follows');
      // Down shows more of the top: 157.9 hidden, at 386 / 430 of the size.
      await t.drag(area, const Offset(0, 30), kind: ui.PointerDeviceKind.mouse);
      await t.pump();
      expect(find.text('Position 29% from the top'), findsOneWidget);
      await press(t, 'Fit');
      expect(find.text('Always centered'), findsOneWidget);
      expect(base.pressable('Center'), findsNothing);
      await press(t, 'Stretch');
      expect(find.text('No position to adjust'), findsOneWidget);
      await press(t, 'Fill');
      expect(find.text('Position 29% from the top'), findsOneWidget);

      Focus.of(t.element(area)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.home);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await t.pump();
      expect(find.text('Position 12% from the top'), findsOneWidget);
      final handle = t.ensureSemantics();
      await t.pump();
      expect(find.bySemanticsLabel('Banner position'), findsOneWidget);
      handle.dispose();
      await press(t, 'Use banner');
      await r.settle(t);
      await load(t);
      expect(saved(c).y, 0.12);

      // The same file keeps it; another starts at the center.
      video('zoo.mp4');
      await picker(t, 'Videos');
      await press(t, 'Next');
      expect(find.text('Position 12% from the top'), findsOneWidget);
      await press(t, 'Back');
      await press(t, 'zoo.mp4, video, 48 seconds');
      await press(t, 'Next');
      expect(find.text('Drag the video up or down'), findsOneWidget);
    });

    testWidgets('Has two when the heights crop different axes', (t) async {
      video('wide.mp4');
      world
        ..width = 1400
        ..height = 200;
      await show(t);
      await open(t);
      await picker(t, 'Videos');
      await press(t, 'wide.mp4, video, 48 seconds');
      await press(t, 'Next');
      expect(find.text('Drag the video left or right'), findsOneWidget);
      expect(find.text('Drag the video up or down'), findsOneWidget);
      expect(t.takeException(), null);
    });
  });

  testWidgets('Reduced motion says so and keeps the choice', (t) async {
    video('harbor.mp4');
    final c = await show(t, still: true);
    await open(t);
    await picker(t, 'Videos');
    await press(t, 'harbor.mp4, video, 48 seconds');
    await press(t, 'Next');
    expect(
      find.text('Off while Reduce motion is on in Denial'),
      findsOneWidget,
    );
    expect(world.playing, isEmpty);
    await press(t, 'Use banner');
    await load(t);
    expect(saved(c).play, true);
  });

  testWidgets('Reset removes the banner and its frame', (t) async {
    final frame = File('${frames().path}/frame-1.png')
      ..createSync(recursive: true);
    final c = await show(t);
    set(c, BannerChoice(path: video('a.mp4'), frame: frame.path));
    await open(t);
    await press(t, 'Sidebar preferences');
    await r.settle(t);
    await press(t, 'Reset');
    await press(t, 'Reset');
    await load(t);
    expect(saved(c).path, '');
    expect(frame.existsSync(), false);
  });

  group('Captures', () {
    for (final (name, dark, height, scale) in [
      ('dark-fit-video', true, 960.0, 1.0),
      ('light-fit-video-600', false, 600.0, 1.0),
      ('dark-fit-video-large-text', true, 960.0, 1.6),
      ('dark-banner-problem', true, 960.0, 1.0),
      ('light-banner-missing', false, 960.0, 1.0),
    ]) {
      testWidgets(name, (t) async {
        final path = video('harbor.mp4');
        video('storm.mp4');
        final c = await show(t, dark: dark, height: height, textScale: scale);
        if (name == 'dark-banner-problem') {
          set(c, BannerChoice(path: path));
          await open(t);
          world.playing.single.onFailed!();
          await load(t);
        } else {
          await open(t);
          await picker(t, 'Videos');
          await press(t, 'harbor.mp4, video, 48 seconds');
          if (name == 'light-banner-missing') File(path).deleteSync();
          await press(t, 'Next');
        }
        await r.settle(t);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/banner/$name.png'),
        );
        expect(t.takeException(), null);
      });
    }
  });
}
