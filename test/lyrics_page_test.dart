// SPDX-License-Identifier: GPL-3.0-only
// Entire real SidebarPanel; every song, timestamp and HTTP reply is synthetic.
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_sidebar/denial_sidebar.dart';
import 'package:denial_sidebar/lyrics_view.dart';
import 'package:denial_sidebar/lyrics.dart';
import 'package:denial_sidebar/media_section.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_test.dart' as m;
import 'lyrics_transport_test.dart' as h;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const words = """version: '1.0'
lines:
- text: Copper kites drift
  start_ms: 1000
  end_ms: 7000
  words:
  - text: 'Copper '
    start_ms: 1000
  - text: 'kites '
    start_ms: 3000
  - text: drift
    start_ms: 5000
- text: Violet gears hum
  start_ms: 8000
  end_ms: 12000
""";

LyricsPainter paint(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<LyricsPainter>()
    .single;
void main() {
  setUpAll(base.loadReviewFonts);
  testWidgets(
    'Full page: real word positions, pause, seek, repeat, track, clock',
    (t) async {
      t.view.physicalSize = const Size(520, 960);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = m.Desk(
        t,
        client: LyricsClient(
          transport: () => h.FakeTransport(
            (_) async => h.json(200, {
              'hasWordSync': true,
              'lyricsfile': words,
              'syncedLyrics':
                  '[00:01]Copper kites drift\n[00:08]Violet gears hum',
            }),
          ),
        ),
      );
      d.c
          .read(shellSettingsProvider.notifier)
          .setPluginOption(onlineLyrics.id, true);
      d.report(m.player(service: m.spotify));
      await d.show();
      await r.settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget);
      final areaClips = t.widgetList<ClipRect>(
        find.ancestor(
          of: find.byType(LyricsViewport),
          matching: find.byType(ClipRect),
        ),
      );
      expect(
        areaClips.every((clip) => clip.clipBehavior == Clip.none),
        true,
        reason: 'steady following must not crop the cached glow',
      );
      expect(t.widget<LyricsViewport>(find.byType(LyricsViewport)).area, 128);
      void report(int ms, {bool playing = true, String id = 'track-1'}) {
        d.report(
          m.player(
            service: m.spotify,
            id: id,
            position: Duration(milliseconds: ms),
            playing: playing,
          ),
        );
      }

      for (final (ms, word) in [
        (2000, 'Copper'),
        (4000, 'kites'),
        (6000, 'drift'),
        (4000, 'kites'),
        (2000, 'Copper'),
      ]) {
        report(ms);
        await t.pump();
        await t.pump();
        final p = paint(t);
        final glowing = p.visible(128).where((v) => v.glow > .01).toList();
        expect(glowing, hasLength(1));
        expect(glowing.single.piece.text.trim(), word);
        expect(glowing.single.scale, greaterThan(1));
      }
      report(4000, playing: false);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(
        paint(t).visible(128).every((v) => v.glow == 0 && v.scale == 1),
        true,
      );
      final paused = paint(t).position.value;
      await t.pump(const Duration(seconds: 3));
      expect(paint(t).position.value, paused);
      expect(t.binding.hasScheduledFrame, false);
      report(9000);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(paint(t).scene.items.last.byWord, false);
      expect(paint(t).scene.items.last.line!.words, isEmpty);
      expect(
        paint(t).visible(128).any((v) => !v.item.byWord && v.glow > 0),
        true,
      );
      report(0); // repeat, then another track
      await t.pump();
      await t.pump();
      expect(paint(t).scene.currentAt(paint(t).position.value), -1);
      report(4000, id: 'synthetic-next');
      await r.settle(t);
      expect(paint(t).scene.currentAt(paint(t).position.value), 0);
      // Measure CPU paint recording with cached glows. This is not GPU raster time.
      final p = paint(t);
      for (var i = 0; i < 10; i++) {
        final recorder = ui.PictureRecorder();
        p.paint(ui.Canvas(recorder), const Size(440, 128));
        recorder.endRecording().dispose();
      }
      final watch = Stopwatch()..start();
      for (var i = 0; i < 300; i++) {
        p.position.value = 3100 + i.toDouble();
        final recorder = ui.PictureRecorder();
        p.paint(ui.Canvas(recorder), const Size(440, 128));
        recorder.endRecording().dispose();
      }
      watch.stop();
      debugPrint(
        'Synthetic cached CPU paint: ${watch.elapsedMicroseconds / 300} us/frame (300 frames; debug tester; excludes raster)',
      );
      await d.hide();
      expect(t.binding.transientCallbackCount, 0);
    },
  );
  for (final height in [960.0, 720.0, 600.0]) {
    for (final dark in [true, false]) {
      for (final text in [1.0, 1.6]) {
        testWidgets('capture $height dark=$dark text=$text DPR=1.5', (t) async {
          final d = m.Desk(
            t,
            size: Size(520, height),
            dark: dark,
            textScale: text,
            dpr: 1.5,
            client: LyricsClient(
              transport: () => h.FakeTransport(
                (_) async => h.json(200, {
                  'hasWordSync': true,
                  'lyricsfile': words,
                  'syncedLyrics': '[00:01]Copper kites drift',
                }),
              ),
            ),
          );
          d.c
              .read(shellSettingsProvider.notifier)
              .setPluginOption(onlineLyrics.id, true);
          d.report(
            m.player(
              service: m.spotify,
              position: const Duration(milliseconds: 3100),
            ),
          );
          await d.show();
          await r.settle(t);
          await r.settle(t);
          final card = t.widget<PlayerCard>(find.byType(PlayerCard));
          expect(card.area, anyOf(0, 30, 128));
          expect(find.byType(SidebarPanel), findsOneWidget);
          expect(t.takeException(), null);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'goldens/lyrics-${height.toInt()}-${dark ? 'dark' : 'light'}-text$text.png',
            ),
          );
          await d.hide();
        });
      }
    }
  }
  testWidgets('Full page reduced motion and tapping a real verse', (t) async {
    final d = m.Desk(
      t,
      reduced: true,
      client: LyricsClient(
        transport: () => h.FakeTransport(
          (_) async => h.json(200, {'hasWordSync': true, 'lyricsfile': words}),
        ),
      ),
    );
    d.c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(onlineLyrics.id, true);
    d.report(
      m.player(
        service: m.spotify,
        position: const Duration(milliseconds: 4000),
      ),
    );
    await d.show();
    await r.settle(t);
    final p = paint(t);
    expect(p.scene.reduced, true);
    expect(p.visible(128).every((v) => v.glow == 0 && v.scale == 1), true);
    expect(t.binding.hasScheduledFrame, false);
    final at =
        t.getTopLeft(find.byType(LyricsViewport)) +
        Offset(30, p.scene.anchor + 10);
    await t.tapAt(at);
    await r.settle(t);
    expect(d.commands.seeks, ['seek 1000']);
    await d.hide();
  });
}
