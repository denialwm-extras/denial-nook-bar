// SPDX-License-Identifier: GPL-3.0-only
// Folders in the banner picker, on real folders and files made here.
import 'dart:async';
import 'dart:io';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:licorice_nook_bar/banner.dart';
import 'package:licorice_nook_bar/banner_media.dart';
import 'package:licorice_nook_bar/banner_picker.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/folder_portal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_test.dart' show Decoder, World;
import 'fakes.dart' show CaptureWorld;
import 'first_page_test.dart' as page;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

/// Writes down which folders are listed.
final class ListedFolders extends IOOverrides {
  final paths = <String>[];
  @override
  Directory createDirectory(String path) =>
      _Folder(super.createDirectory(path), paths);
}

class _Folder implements Directory {
  _Folder(this.real, this.listed);
  final Directory real;
  final List<String> listed;
  @override
  String get path => real.path;
  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) {
    listed.add(recursive ? '$path, recursive' : path);
    return real.list(recursive: recursive, followLinks: followLinks);
  }

  @override
  Object? noSuchMethod(Invocation call) => throw UnsupportedError(
    'The picker only lists folders, and does not call ${call.memberName}',
  );
}

const denied =
    'The folder "Private" can\'t be opened. '
    'You may not have permission to see it.';
String missing(String name) =>
    'The folder "$name" does not exist. It may have been moved or deleted.';

void main() {
  setUpAll(base.loadReviewFonts);
  late Directory home;
  late World world;
  setUp(() {
    home = Directory.systemTemp.createTempSync('sidebar-folders');
    world = World();
    for (final name in ['Pictures', 'Videos']) {
      Directory('${home.path}/$name').createSync();
    }
  });
  tearDown(() {
    sidebar.close();
    home.deleteSync(recursive: true);
  });

  void folder(String path) =>
      Directory('${home.path}/$path').createSync(recursive: true);

  /// The decoder of the tests plays anything with this start.
  void video(String path) {
    folder(File(path).parent.path);
    File('${home.path}/$path')
        .writeAsBytesSync([0, 0, 0, 24, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
  }

  Future<void> picture(
    WidgetTester t,
    String path, [
    Color color = Colors.teal,
  ]) async {
    folder(File(path).parent.path);
    await t.runAsync(() => page.writePicture('${home.path}/$path', color));
  }

  Future<ProviderContainer> show(
    WidgetTester t, {
    bool dark = true,
    double height = 960,
    double textScale = 1,
    bool realVideo = false,
    CaptureWorld? system,
  }) => page.show(
    t,
    capture: system,
    paths: RuntimePaths(environment: {'HOME': home.path}),
    dark: dark,
    size: Size(520, height),
    textScale: textScale,
    clock: () => DateTime(2030, 1, 1, 12),
    overrides: [
      if (!realVideo) ...[
        bannerDecoderProvider.overrideWithValue(() => Decoder(world)),
        videoAvailableProvider.overrideWith((_) async => true),
      ],
    ],
  );

  /// Lets real reads finish. The clock of the test moves by [step] each time.
  Future<void> load(WidgetTester t, [int step = 16]) async {
    for (var i = 0; i < 24; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
      await t.pump(Duration(milliseconds: step));
    }
  }

  Future<void> until(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await load(t);
    }
    expect(done(), true);
  }

  Finder button(String label) {
    final open = find.byType(BannerPicker);
    return open.evaluate().isEmpty
        ? base.pressable(label)
        : find.descendant(of: open, matching: base.pressable(label));
  }

  Future<void> press(WidgetTester t, String label, [int step = 16]) async {
    await t.ensureVisible(button(label));
    await t.pump();
    await t.tap(button(label));
    await t.pump();
    await load(t, step);
  }

  Future<void> picker(WidgetTester t, [String? tab]) async {
    sidebar.open(1);
    await r.settle(t);
    await load(t);
    await t.tapAt(
      t.getCenter(base.pressable('Choose a banner')) - const Offset(100, 0),
    );
    await r.settle(t);
    await load(t);
    if (tab != null) await press(t, tab);
  }

  /// What the list has, in the order of the screen.
  List<String> listed(WidgetTester t) => [
    for (final e
        in find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Pressable),
            )
            .evaluate())
      (e.widget as Pressable).label.split(',').first,
  ];

  bool selected(WidgetTester t, String tab) =>
      t.widget<Pressable>(button(tab)).selected!;

  String? focused() =>
      primaryFocus?.context?.findAncestorWidgetOfExactType<Pressable>()?.label;

  ScrollPosition list(WidgetTester t) => t
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

  testWidgets('Folders are shown when a tab has nothing else', (t) async {
    folder('Pictures/Summer');
    folder('Videos/Trips');
    video('Videos/Trips/harbor.mp4');
    await show(t);
    await picker(t);
    expect(button('Summer, folder'), findsOneWidget);
    expect(find.text('No pictures in this folder'), findsNothing);
    await press(t, 'Videos');
    expect(button('Trips, folder'), findsOneWidget);
    expect(find.text('No videos in this folder'), findsNothing);
    await press(t, 'Trips, folder');
    expect(button('harbor.mp4, video, 48 seconds'), findsOneWidget);
  });

  testWidgets('Folders come first, both by name, without hidden ones', (
    t,
  ) async {
    for (final name in ['beta', 'Alpha', 'Gamma', '.secret']) {
      folder('Pictures/$name');
    }
    // A folder with the name of a picture is still a folder.
    folder('Pictures/delta.png');
    for (final name in ['b.mp4', 'A.mp4', 'c.mp4', '.d.mp4']) {
      video('Pictures/$name');
    }
    File('${home.path}/Pictures/notes.txt').createSync();
    Link('${home.path}/Pictures/nowhere').createSync('${home.path}/nowhere');
    await show(t);
    await picker(t);
    expect(listed(t), [
      'Alpha', 'beta', 'delta.png', 'Gamma', //
      'A.mp4', 'b.mp4', 'c.mp4',
    ]);
    expect(t.takeException(), null);
  });

  testWidgets('A folder says what it is, with its whole name', (t) async {
    final semantics = t.ensureSemantics();
    const long = 'The pictures of a very long journey along the northern coast';
    folder('Pictures/$long');
    await picture(t, 'Pictures/$long/boat.png');
    await show(t);
    await picker(t);
    final tile = button('$long, folder');
    expect(
      t.getSemantics(find.bySemanticsLabel('$long, folder')),
      isSemantics(label: '$long, folder', isButton: true, hasTapAction: true),
    );
    expect(base.hint(long), findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.folder)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(RawImage)),
      findsNothing,
    );
    await press(t, '$long, folder');
    expect(button('Back from $long'), findsOneWidget);
    expect(base.hint('Back from $long'), findsOneWidget);
    expect(t.takeException(), null);
    semantics.dispose();
  });

  testWidgets('Enter and Space open a folder, and the focus follows', (
    t,
  ) async {
    folder('Pictures/a');
    folder('Pictures/b/c');
    await show(t);
    await picker(t);
    Future<void> tabTo(String label) async {
      for (var i = 0; i < 30 && focused() != label; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(focused(), label);
    }

    await tabTo('b, folder');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await load(t);
    expect(listed(t), ['c']);
    expect(focused(), 'Back from b');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(focused(), 'c, folder');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await load(t);
    expect(focused(), 'Back from c');
    expect(find.text('No pictures in this folder'), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await load(t);
    expect(focused(), 'c, folder');
    await tabTo('Back from b');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await load(t);
    expect(listed(t), ['a', 'b']);
    expect(focused(), 'b, folder');
    expect(find.byIcon(Icons.arrow_back), findsNothing);

    // The folder is deleted meanwhile, so there is no tile to go back to.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await load(t);
    Directory('${home.path}/Pictures/b').deleteSync(recursive: true);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await load(t);
    expect(listed(t), ['a']);
    expect(focused(), 'Pictures');

    // Closes the picker from a folder too.
    await press(t, 'a, folder');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await r.settle(t);
    expect(find.byType(BannerPicker), findsNothing);
    expect(button('Choose a banner'), findsOneWidget);
  });

  testWidgets('A folder starts at its top, and going back returns', (t) async {
    for (var i = 10; i < 60; i++) {
      folder('Pictures/f$i');
      video('Pictures/f59/v$i.mp4');
    }
    await show(t);
    await picker(t);
    list(t).jumpTo(list(t).maxScrollExtent);
    await load(t);
    final before = list(t).pixels;
    expect(before, greaterThan(200));
    await press(t, 'f59, folder');
    expect(list(t).pixels, 0);
    expect(list(t).maxScrollExtent, greaterThan(200));
    list(t).jumpTo(300);
    await press(t, 'Back from f59');
    expect(list(t).pixels, before);
    expect(focused(), 'f59, folder');
  });

  testWidgets('The second click of a double click does nothing', (t) async {
    folder('Pictures/a/b/c');
    await show(t);
    await picker(t);
    final at = t.getCenter(button('a, folder'));
    await press(t, 'a, folder', 1);
    final inner = t.getRect(button('b, folder'));
    expect(inner.width, greaterThan(0));
    await press(t, 'b, folder', 1);
    expect(button('Back from a'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
    await press(t, 'b, folder');
    expect(button('Back from b'), findsOneWidget);
    await press(t, 'Back from b');
    await press(t, 'Back from a', 1);
    await t.tapAt(at);
    await load(t);
    expect(button('a, folder'), findsOneWidget);
  });

  testWidgets('A tab opens at its own folder, and the choice stays', (t) async {
    video('Pictures/Summer/harbor.mp4');
    video('Videos/Trips/storm.mp4');
    await show(t);
    await picker(t);
    await press(t, 'Summer, folder');
    await press(t, 'harbor.mp4, video, 48 seconds');
    const chosen = 'harbor.mp4 • Video, 1280 x 720, 0:48';
    expect(find.text(chosen), findsOneWidget);
    await press(t, 'Videos');
    expect(listed(t), ['Trips']);
    expect(find.text(chosen), findsOneWidget);
    await press(t, 'Pictures');
    expect(listed(t), ['Summer']);
    await press(t, 'Summer, folder');
    expect(
      t.widget<Pressable>(button('harbor.mp4, video, 48 seconds')).selected,
      true,
    );
    expect(find.text(chosen), findsOneWidget);
  });

  testWidgets('Back from Fit banner returns to the folder and the file', (
    t,
  ) async {
    for (var i = 10; i < 50; i++) {
      video('Videos/Trips/2029/v$i.mp4');
    }
    await show(t);
    await picker(t, 'Videos');
    await press(t, 'Trips, folder');
    await press(t, '2029, folder');
    list(t).jumpTo(list(t).maxScrollExtent);
    await load(t);
    const last = 'v49.mp4, video, 48 seconds';
    await until(t, () => button(last).evaluate().isNotEmpty);
    await press(t, last);
    final before = list(t).pixels;
    await press(t, 'Next');
    expect(find.text('Fit banner'), findsOneWidget);
    await press(t, 'Back');
    await until(t, () => button(last).evaluate().isNotEmpty);
    expect(selected(t, 'Videos'), true);
    expect(button('Back from 2029'), findsOneWidget);
    expect(t.widget<Pressable>(button(last)).selected, true);
    expect(list(t).pixels, before);

    // Deleted when Next is pressed, and later when it is applied.
    const gone = '"v49.mp4" was moved or deleted. Choose another file.';
    final file = File('${home.path}/Videos/Trips/2029/v49.mp4');
    await press(t, 'Next');
    file.deleteSync();
    await press(t, 'Use banner');
    expect(find.text(gone), findsOneWidget);
    expect(button('Back from 2029'), findsOneWidget);
    expect(button(last), findsNothing);
    const other = 'v48.mp4, video, 48 seconds';
    await until(t, () => button(other).evaluate().isNotEmpty);
    await press(t, other);
    expect(find.text(gone), findsNothing);
    File('${home.path}/Videos/Trips/2029/v48.mp4').deleteSync();
    await press(t, 'Next');
    expect(
      find.text('"v48.mp4" was moved or deleted. Choose another file.'),
      findsOneWidget,
    );
    expect(button('Back from 2029'), findsOneWidget);
    await press(t, 'Back from 2029');
    expect(button('Back from Trips'), findsOneWidget);
  });

  testWidgets('A folder that is empty, gone or closed says which', (t) async {
    folder('Pictures/Empty');
    folder('Pictures/Private');
    folder('Pictures/Lost');
    folder('Pictures/Swapped');
    // Only a picture, so the Videos tab has no file to show.
    await picture(t, 'Videos/lake.png');
    final private = '${home.path}/Pictures/Private';
    Process.runSync('chmod', ['000', private]);
    addTearDown(() => Process.runSync('chmod', ['700', private]));
    final root = Process.runSync('id', ['-u']).stdout.toString().trim() == '0';
    await show(t);
    await picker(t);
    await press(t, 'Empty, folder');
    expect(find.text('No pictures in this folder'), findsOneWidget);
    await press(t, 'Back from Empty');
    if (!root) {
      await press(t, 'Private, folder');
      expect(find.text(denied), findsOneWidget);
      expect(find.text('No pictures in this folder'), findsNothing);
      await press(t, 'Back from Private');
    }
    Directory('${home.path}/Pictures/Lost').deleteSync();
    await press(t, 'Lost, folder');
    expect(find.text(missing('Lost')), findsOneWidget);
    await press(t, 'Back from Lost');
    expect(button('Lost, folder'), findsNothing);
    Directory('${home.path}/Pictures/Swapped').deleteSync();
    File('${home.path}/Pictures/Swapped').createSync();
    await press(t, 'Swapped, folder');
    expect(find.text(missing('Swapped')), findsOneWidget);

    await press(t, 'Videos');
    expect(find.text('No videos in this folder'), findsOneWidget);
    if (!root) Process.runSync('chmod', ['700', private]);
    Directory('${home.path}/Pictures').deleteSync(recursive: true);
    await press(t, 'Pictures');
    expect(find.text(missing('Pictures')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(t.takeException(), null);
  });

  testWidgets('A folder deleted while open is told, with a way back', (
    t,
  ) async {
    video('Videos/Trips/2029/harbor.mp4');
    folder('Videos/Other');
    // Two sentences and the button have to fit.
    await show(t, height: 600, textScale: 1.6);
    await picker(t, 'Videos');
    await press(t, 'Trips, folder');
    await press(t, '2029, folder');
    await press(t, 'harbor.mp4, video, 48 seconds');
    Directory('${home.path}/Videos/Trips').deleteSync(recursive: true);
    await press(t, 'Next');
    expect(find.text(missing('2029')), findsOneWidget);
    await press(t, 'Back from 2029');
    expect(find.text(missing('Trips')), findsOneWidget);
    expect(focused(), 'Back from Trips');
    await press(t, 'Back from Trips');
    expect(listed(t), ['Other']);
    expect(t.takeException(), null);
  });

  testWidgets('Links in a circle lead back the way they came', (t) async {
    folder('Pictures/a');
    folder('elsewhere/deep');
    video('elsewhere/harbor.mp4');
    Link('${home.path}/Pictures/a/around').createSync('${home.path}/Pictures');
    Link('${home.path}/Pictures/a/out').createSync('${home.path}/elsewhere');
    Link('${home.path}/Pictures/self').createSync('${home.path}/Pictures/self');
    await show(t);
    await picker(t);
    expect(listed(t), ['a']);
    for (var i = 0; i < 3; i++) {
      await press(t, 'a, folder');
      expect(listed(t), ['around', 'out']);
      await press(t, 'around, folder');
      expect(listed(t), ['a']);
    }
    await press(t, 'a, folder');
    await press(t, 'out, folder');
    expect(listed(t), ['deep', 'harbor.mp4']);
    await press(t, 'Back from out');
    for (var i = 0; i < 3; i++) {
      await press(t, 'Back from a');
      await press(t, 'Back from around');
    }
    await press(t, 'Back from a');
    expect(listed(t), ['a']);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('Many files hide no folder, and pictures hide no video', (
    t,
  ) async {
    for (var i = 0; i < 2100; i++) {
      File('${home.path}/Pictures/a$i.png').createSync();
      File('${home.path}/Videos/a$i.png').createSync();
    }
    folder('Pictures/zz');
    video('Videos/zz.mp4');
    await show(t);
    await picker(t);
    await until(t, () => listed(t).isNotEmpty);
    expect(listed(t).first, 'zz');
    final files = t
        .widgetList<SliverGrid>(find.byType(SliverGrid, skipOffstage: false))
        .last;
    expect(files.delegate.estimatedChildCount, 2000);
    await press(t, 'Videos');
    await until(t, () => listed(t).isNotEmpty);
    expect(listed(t), ['zz.mp4']);
  });

  testWidgets('Reads the open folder only, and no file before its tile', (
    t,
  ) async {
    for (var i = 10; i < 99; i++) {
      video('Videos/Trips/v$i.mp4');
      video('Videos/Trips/2029/deeper/w$i.mp4');
    }
    folder('Videos/Other/deep');
    final spy = ListedFolders();
    await show(t);
    IOOverrides.global = spy;
    addTearDown(() => IOOverrides.global = null);
    await picker(t);
    final root = '${home.path}/Videos';
    spy.paths.clear();
    await press(t, 'Videos');
    expect(spy.paths, [root]);
    expect(world.all, isEmpty, reason: 'nothing in a folder is read');
    world.slow = Completer();
    await press(t, 'Trips, folder');
    expect(spy.paths, [root, '$root/Trips']);
    expect(world.all.where((d) => d.frames > 0).length, 2);
    await press(t, '2029, folder');
    expect(spy.paths, [root, '$root/Trips', '$root/Trips/2029']);
    expect(world.all.every((d) => d.closed), true, reason: 'the reading ends');
    world.slow!.complete();
    await load(t);
    expect(world.all.where((d) => d.frames > 0).length, 2);
    IOOverrides.global = null;
  });

  for (final (name, kind) in [
    ('café #2 50%.png', 'picture'),
    ('Übung %23 100%.gif', 'animated GIF'),
    ('été #1 %d.mp4', 'video, 1 seconds'),
  ]) {
    testWidgets('From a folder to the page: $kind', (t) async {
      const inside = 'Plage 100% #1 à côté';
      final type = name.split('.').last;
      final root = type == 'mp4' ? 'Videos' : 'Pictures';
      final path = '${home.path}/$root/$inside/$name';
      folder('$root/$inside');
      if (type == 'png') {
        await picture(t, '$root/$inside/$name');
      } else {
        final made = await t.runAsync(
          () => Process.run('/usr/bin/ffmpeg', [
            '-v', 'error', '-nostdin', '-y', '-f', 'lavfi', '-i', //
            'testsrc2=s=320x180:r=10:d=1', '-pix_fmt',
            type == 'gif' ? 'rgb8' : 'yuv420p', 'file:$path',
          ]),
        );
        expect(made!.exitCode, 0, reason: '${made.stderr}');
      }
      final c = await show(t, realVideo: true);
      await picker(t, root);
      await press(t, '$inside, folder');
      await until(t, () => button('$name, $kind').evaluate().isNotEmpty);
      await press(t, '$name, $kind');
      await press(t, 'Next');
      expect(find.text('Fit banner'), findsOneWidget);
      await until(
        t,
        () => t.widget<Pressable>(button('Use banner')).onTap != null,
      );
      await press(t, 'Stretch');
      await press(t, 'Use banner');
      await until(t, () => find.byType(BannerPicker).evaluate().isEmpty);
      final choice = BannerChoice.decode(
        page.saved(c, banner.id)! as String,
        page.saved(c, bannerStyle.id)! as String,
      );
      expect(choice.path, path);
      expect(choice.fit, BannerFit.stretch);
      expect(choice.frame.isNotEmpty, type == 'mp4');
      // The page draws the file, and has nothing to say about it.
      final drawn = find.descendant(
        of: find.byType(BannerImage),
        matching: find.byType(RawImage),
      );
      await until(
        t,
        () =>
            drawn.evaluate().isNotEmpty &&
            t.widget<RawImage>(drawn.last).image != null,
      );
      final image = t.widget<RawImage>(drawn.last).image!;
      expect(
        image.width / image.height,
        closeTo(type == 'png' ? 10 / 3 : 16 / 9, 0.1),
      );
      expect(c.read(bannerFileProvider(path)).hasError, false);
      expect(t.takeException(), null);
      sidebar.close();
      await r.settle(t);
      await t.pumpWidget(const SizedBox());
      await load(t);
    });
  }

  group('The folder of a tab', () {
    late CaptureWorld system;
    setUp(() => system = CaptureWorld());

    /// Presses Choose folder. The panel is gone while the dialog is open.
    Future<void> choose(WidgetTester t) async {
      system.dialog = Completer();
      await press(t, 'Choose folder');
      await r.settle(t);
      expect(sidebar.opened, false);
      expect(find.byType(SidebarPanel), findsNothing);
    }

    Future<void> answer(WidgetTester t, String? path) async {
      system.dialog!.complete(path);
      await r.settle(t);
      await load(t);
      expect((sidebar.opened, sidebar.monitor), (true, 1));
      expect(find.byType(BannerPicker), findsOneWidget);
    }

    testWidgets('Each tab keeps its own, below which folders open', (t) async {
      folder('Pictures/Usual');
      video('Photos of mine/2029/harbor.mp4');
      video('Films/lake.mp4');
      final c = await show(t, system: system);
      await picker(t);
      expect(find.text('~/Pictures'), findsOneWidget);
      expect(button('Use default folder'), findsNothing);
      await choose(t);
      expect(system.asked, '${home.path}/Pictures');
      // As some dialogs answer.
      await answer(t, '${home.path}/Photos of mine/');
      expect(selected(t, 'Pictures'), true);
      expect(find.text('~/Photos of mine'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(listed(t), ['2029']);
      await press(t, '2029, folder');
      expect(listed(t), ['harbor.mp4']);
      await press(t, 'Back from 2029');
      expect(listed(t), ['2029']);

      await press(t, 'Videos');
      expect(find.text('~/Videos'), findsOneWidget);
      await choose(t);
      await answer(t, '${home.path}/Films');
      expect(selected(t, 'Videos'), true);
      expect(listed(t), ['lake.mp4']);
      expect(
        [for (final o in bannerFolders) page.saved(c, o.id)],
        ['${home.path}/Photos of mine', null, '${home.path}/Films'],
      );

      // They are still there the next time, and one goes back alone.
      sidebar.close();
      await r.settle(t);
      await picker(t);
      expect(selected(t, 'Pictures'), true);
      expect(listed(t), ['2029']);
      await press(t, '2029, folder');
      await press(t, 'Use default folder');
      expect(listed(t), ['Usual']);
      expect(find.text('~/Pictures'), findsOneWidget);
      expect(button('Use default folder'), findsNothing);
      await press(t, 'Videos');
      expect(listed(t), ['lake.mp4']);
      expect(t.takeException(), null);
    });

    testWidgets('Cancelling returns to the same place and file', (t) async {
      for (var i = 0; i < 40; i++) {
        folder('Videos/Trips/${100 + i}');
      }
      video('Videos/Trips/harbor.mp4');
      final c = await show(t, system: system);
      await picker(t, 'Videos');
      await press(t, 'Trips, folder');
      list(t).jumpTo(list(t).maxScrollExtent);
      await load(t);
      await press(t, 'harbor.mp4, video, 48 seconds');
      final before = list(t).pixels;
      expect(before, greaterThan(100));
      await choose(t);
      expect(system.asked, '${home.path}/Videos/Trips');
      await answer(t, null);
      expect(selected(t, 'Videos'), true);
      expect(button('Back from Trips'), findsOneWidget);
      expect(list(t).pixels, before);
      expect(find.text('harbor.mp4 • Video, 1280 x 720, 0:48'), findsOneWidget);
      for (final option in bannerFolders) {
        expect(page.saved(c, option.id), null);
      }
      // Only after the dialog: the next time starts anew.
      sidebar.close();
      await r.settle(t);
      await picker(t);
      expect(selected(t, 'Pictures'), true);
      expect(find.text('Nothing selected'), findsOneWidget);
    });

    testWidgets('An answer before the panel has left is not lost', (t) async {
      video('Films/lake.mp4');
      await show(t, system: system);
      await picker(t, 'Videos');
      system.dialog = Completer();
      await t.tap(button('Choose folder'));
      await t.pump(const Duration(milliseconds: 40));
      expect(sidebar.opened, false);
      expect(find.byType(BannerPicker), findsOneWidget);
      await answer(t, '${home.path}/Films');
      expect(listed(t), ['lake.mp4']);
      expect(selected(t, 'Videos'), true);
    });

    testWidgets('The panel opened meanwhile can take the request back', (
      t,
    ) async {
      final c = await show(t, system: system);
      await picker(t);
      await choose(t);
      await picker(t);
      expect(
        find.text('Choose a folder in the system dialog.'),
        findsOneWidget,
      );
      expect(button('Choose folder'), findsNothing);
      await t.tap(button('Cancel').first);
      await r.settle(t);
      await load(t);
      expect(system.calls, ['pick', 'cancel dialog']);
      expect(button('Choose folder'), findsOneWidget);
      expect(page.saved(c, bannerFolders.first.id), null);
    });

    testWidgets('An answer during Fit banner is there after it', (t) async {
      video('Videos/Trips/harbor.mp4');
      video('Films/lake.mp4');
      await show(t, system: system);
      await picker(t, 'Videos');
      await press(t, 'Trips, folder');
      await press(t, 'harbor.mp4, video, 48 seconds');
      await choose(t);
      await picker(t);
      await press(t, 'Next');
      expect(find.text('Fit banner'), findsOneWidget);
      await answer(t, '${home.path}/Films');
      expect(find.text('Fit banner'), findsOneWidget);
      await press(t, 'Back');
      expect(listed(t), ['lake.mp4']);
      expect(selected(t, 'Videos'), true);
      expect(t.takeException(), null);
    });

    testWidgets('A dialog that fails is told, with nothing changed', (t) async {
      folder('Pictures/Usual');
      final c = await show(t, system: system, height: 600, textScale: 1.6);
      await picker(t);
      const failed = 'Could not open folder picker. Try again.';
      // Not even asked: the panel stays.
      await press(t, 'Choose folder');
      expect(sidebar.opened, true);
      expect(find.text(failed), findsOneWidget);
      await press(t, 'Videos');
      expect(find.text(failed), findsNothing);
      await press(t, 'Pictures');
      // After it was asked.
      await choose(t);
      system.dialog!.completeError(const PortalException());
      await r.settle(t);
      await load(t);
      expect(find.text(failed), findsOneWidget);
      expect(listed(t), ['Usual']);
      expect(page.saved(c, bannerFolders.first.id), null);
      // Old news the next time.
      sidebar.close();
      await r.settle(t);
      await picker(t);
      expect(find.text(failed), findsNothing);
      expect(t.takeException(), null);
    });

    testWidgets('A chosen folder that is gone is told, with a way out', (
      t,
    ) async {
      folder('Pictures/Usual');
      folder('Films');
      final c = await show(t, system: system, height: 600, textScale: 1.6);
      page.save(c, bannerFolders.first.id, '${home.path}/Films/Old');
      await picker(t);
      final note =
          '${missing('Old')} Choose another folder, or go back to the default.';
      expect(find.text(note), findsOneWidget);
      await choose(t);
      await answer(t, null);
      expect(find.text(note), findsOneWidget);
      // The same folder again, which is there now.
      folder('Films/Old/New');
      await choose(t);
      await answer(t, '${home.path}/Films/Old');
      expect(listed(t), ['New']);
      Directory('${home.path}/Films').deleteSync(recursive: true);
      await press(t, 'Videos');
      await press(t, 'Pictures');
      expect(find.text(note), findsOneWidget);
      await press(t, 'Use default folder');
      expect(listed(t), ['Usual']);
      expect(t.takeException(), null);
    });

    testWidgets('It stays when the preferences are reset', (t) async {
      final c = await show(t, system: system);
      page.save(c, bannerFolders.first.id, '${home.path}/Films');
      late WidgetRef ref;
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Consumer(
            builder: (_, r, _) {
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      resetPreferences(ref);
      expect(page.saved(c, bannerFolders.first.id), '${home.path}/Films');
    });
  });

  group('Captures', () {
    for (final (name, dark, height, scale) in [
      ('dark-folders', true, 960.0, 1.0),
      ('light-folders', false, 960.0, 1.0),
      ('dark-folders-large-text', true, 960.0, 1.6),
      ('dark-folder-open', true, 960.0, 1.0),
      ('light-folder-open', false, 960.0, 1.0),
      ('light-folder-open-large-text-600', false, 600.0, 1.6),
      ('dark-folder-missing', true, 960.0, 1.0),
      ('dark-folder-chosen', true, 960.0, 1.0),
      ('light-folder-chosen-gone-large-text-600', false, 600.0, 1.6),
    ]) {
      testWidgets(name, (t) async {
        const long = 'Evening walks along the northern coast';
        for (final path in ['Summer', 'City at night', long, 'Garden']) {
          folder('Pictures/$path');
        }
        folder('Pictures/$long/Lighthouse');
        await picture(t, 'Pictures/lake.png');
        await picture(t, 'Pictures/field.png', Colors.green);
        await picture(t, 'Pictures/$long/dusk.png', Colors.deepPurple);
        await picture(t, 'Pictures/$long/pier.png', Colors.indigo);
        video('Pictures/$long/harbor.mp4');
        final c = await show(t, dark: dark, height: height, textScale: scale);
        if (name.contains('chosen')) {
          final gone = name.contains('gone') ? '/Winter' : '';
          final path = '${home.path}/Pictures/$long$gone';
          page.save(c, bannerFolders.first.id, path);
        }
        await picker(t);
        if (name.contains('missing')) {
          Directory('${home.path}/Pictures/Garden').deleteSync();
          await press(t, 'Garden, folder');
        } else if (name.contains('open')) {
          await press(t, '$long, folder');
          await press(t, 'dusk.png, picture');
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
