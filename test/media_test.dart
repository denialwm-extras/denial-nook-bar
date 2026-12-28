// SPDX-License-Identifier: GPL-3.0-only
// Seeking, lyrics timing, player preference and consent, on the test clock
// and against a synthetic player. Nothing here reaches a real player or network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/media_section.dart';
import 'package:licorice_nook_bar/lyrics.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/lyrics_view.dart';
import 'package:licorice_nook_bar/media_position.dart';
import 'package:licorice_nook_bar/player_choice.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_transport_test.dart' as http;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

Finder lyric(String text) => find.byWidgetPredicate(
  (w) => w is LyricsViewport && w.lines.any((line) => line.text == text),
);

const spotify = 'org.mpris.MediaPlayer2.spotify';
const browser = 'org.mpris.MediaPlayer2.chromium.instance1';

MprisPlaybackState player({
  String service = browser,
  String id = 'track-1',
  Duration position = Duration.zero,
  Duration length = const Duration(seconds: 100),
  DateTime? at,
  bool playing = true,
  bool canSeek = true,
}) => MprisPlaybackState(
  serviceName: service,
  identity: service.split('.')[3],
  title: 'Song $id',
  artists: const ['Test artist'],
  album: 'Test album',
  artUrl: '',
  length: length,
  position: position,
  observedAt: at ?? DateTime(2026),
  status: playing ? MprisPlaybackStatus.playing : MprisPlaybackStatus.paused,
  canGoNext: true,
  canGoPrevious: true,
  canPlay: true,
  canPause: true,
  canSeek: canSeek,
  trackId: id,
);

/// Every command the plugin sends, in order.
class Commands extends base.Commands {
  final sent = <String>[];
  @override
  Future<void> seek(Duration position) async =>
      sent.add('seek ${position.inMilliseconds}');
  @override
  Future<void> choosePlayer(String? service) async =>
      sent.add('choose $service');
  List<String> get seeks => sent.where((c) => c.startsWith('seek')).toList();
}

class PlayerList extends Notifier<List<MprisPlaybackState>> {
  @override
  List<MprisPlaybackState> build() => [];
  void update(List<MprisPlaybackState> value) => state = value;
}

final playerList = NotifierProvider<PlayerList, List<MprisPlaybackState>>(
  PlayerList.new,
);
final asyncPlayers = Provider<AsyncValue<List<MprisPlaybackState>>>(
  (ref) => AsyncData(ref.watch(playerList)),
);

class Services extends r.Services {
  Services(this.log);
  final Commands log;
  late final provider = Provider<MediaCommands>((_) => log);
  @override
  get mediaPlayers => asyncPlayers;
  @override
  get mediaCommands => provider;
}

/// The Media page with a player whose reports the test writes.
class Desk {
  Desk(
    this.t, {
    this.client,
    this.size = const Size(520, 960),
    this.dark = true,
    this.textScale = 1,
    this.reduced = false,
    this.dpr = 1,
  }) {
    c = r.container(clock: now);
    addTearDown(c.dispose);
  }
  final WidgetTester t;
  final LyricsClient? client;
  final Size size;
  final bool dark, reduced;
  final double textScale, dpr;
  late final ProviderContainer c;
  final commands = Commands();
  late final services = Services(commands);
  DateTime now() => t.binding.clock.now();

  void report(MprisPlaybackState value) => c
      .read(r.media.notifier)
      .update(value.observedAt == DateTime(2026) ? at(value) : value);
  MprisPlaybackState at(MprisPlaybackState p) => player(
    service: p.serviceName,
    id: p.trackId,
    position: p.position,
    length: p.length,
    playing: p.playing,
    canSeek: p.canSeek,
    at: now(),
  );

  Future<void> show() async {
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      r.app(
        c,
        Center(
          child: SizedBox(
            width: 450,
            height: size.height,
            child: SidebarPanel(services: services, lyricsClient: client),
          ),
        ),
        size: size,
        dpr: dpr,
        dark: dark,
        textScale: textScale,
        reduced: reduced,
      ),
    );
    await t.pump();
    await t.pump();
  }

  PlayerModel get model =>
      t.widget<PositionBar>(find.byType(PositionBar)).model;
  double get bar => model.fraction;
  Finder get track => find.descendant(
    of: find.byType(PositionBar),
    matching: find.byWidgetPredicate(
      (w) => w is GestureDetector && w.onHorizontalDragUpdate != null,
    ),
  );
  Rect get rect => t.getRect(track);
  Future<void> pick(String service) async {
    await t.tap(base.pressable('Switch player'));
    await r.settle(t);
    await t.tap(
      find.byWidgetPredicate(
        (w) =>
            w is Pressable && w.label.startsWith('${service.split('.')[3]},'),
      ),
    );
    await r.settle(t);
  }

  /// A point on the bar, whose track is inset by the overlay's radius.
  Offset on(double fraction) =>
      Offset(rect.left + rect.width * fraction, rect.center.dy);

  Future<TestGesture> drag(double from, List<double> to) async {
    final g = await t.startGesture(on(from));
    for (final value in to) {
      await g.moveTo(on(value));
      await t.pump(const Duration(milliseconds: 16));
    }
    return g;
  }

  Future<void> hide() async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }
}

/// The real sidebar surface, open or closed, as the shell keeps it mounted.
class Surface extends Desk {
  Surface(super.t);
  final active = ValueNotifier(true);

  @override
  Future<void> show() async {
    addTearDown(sidebar.close);
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      r.app(
        c,
        ValueListenableBuilder(
          valueListenable: active,
          // The shell turns tickers off while a surface is hidden.
          builder: (context, on, child) =>
              TickerMode(enabled: on, child: child!),
          child: SidebarView(
            surface: ShellSurfaceContext(
              environment: r.environment(1),
              events: const Stream.empty(),
              services: services,
            ),
          ),
        ),
      ),
    );
    await t.pump();
  }

  Future<void> open() async {
    sidebar.open(1);
    await r.settle(t);
    expect(find.byType(PlayerCard), findsOneWidget);
  }

  Future<void> close() async {
    sidebar.close();
    await r.settle(t);
    expect(find.byType(SidebarPanel), findsNothing);
  }

  Future<void> players(List<MprisPlaybackState> value) async {
    c.read(playerList.notifier).update(value);
    await t.pump();
    await t.pump();
  }
}

/// Counts HTTP clients and refuses to make one.
class NoNetwork extends HttpOverrides {
  int asked = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    asked++;
    throw StateError('No network in tests');
  }
}

final example = [
  for (var i = 0; i < 40; i++)
    LyricLine(Duration(milliseconds: 1000 + i * 1370), 'Example line $i'),
];

/// A lyrics view on a controlled clock that records when each line changed.
class Stage {
  Stage(this.t);
  final WidgetTester t;
  final changes = <({int line, DateTime at})>[];
  MprisPlaybackState? playback;
  DateTime now() => t.binding.clock.now();
  Future<void> play(
    Duration position, {
    bool playing = true,
    String id = 'track-1',
    bool still = false,
  }) async {
    playback = player(
      id: id,
      position: position,
      playing: playing,
      at: now(),
      length: const Duration(seconds: 60),
    );
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Material(
            child: SizedBox(
              height: 128,
              width: 420,
              child: LyricsViewport(
                lines: example,
                playback: playback!,
                area: 128,
                now: now,
              ),
            ),
          ),
        ),
      ),
    );
  }

  LyricsPainter get painter => t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<LyricsPainter>()
      .single;
  int get shown {
    final scene = painter.scene;
    final at = scene.currentAt(painter.position.value);
    return at < 0
        ? -1
        : example.indexOf(
            scene.items[at].line ?? const LyricLine(Duration.zero, ''),
          );
  }

  double get offset => painter.offset;

  /// Runs in uneven frames, like a busy desktop.
  Future<void> run(Duration time) async {
    final end = now().add(time);
    for (var i = 0; now().isBefore(end); i++) {
      final left = end.difference(now());
      final step = Duration(milliseconds: const [16, 33, 17, 50][i % 4]);
      final old = shown;
      await t.pump(step < left ? step : left);
      if (shown != old) changes.add((line: shown, at: now()));
    }
  }
}

void main() {
  setUpAll(base.loadReviewFonts);

  group('Seek', () {
    testWidgets('One drag shows the finger and sends one seek', (t) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await d.show();
      expect(d.bar, closeTo(0.1, 1e-6));
      final g = await d.drag(0.1, [0.2, 0.35, 0.6, 0.5]);
      expect(d.commands.sent, isEmpty, reason: 'still dragging');
      expect(d.bar, closeTo(0.5, 0.01));
      // A report during the drag does not move the bar.
      d.report(player(position: const Duration(seconds: 11), playing: false));
      await t.pump();
      expect(d.bar, closeTo(0.5, 0.01));
      await g.up();
      await t.pump();
      final held = d.bar;
      expect(d.commands.seeks, [
        'seek ${(held * 100000).round()}',
      ], reason: 'exactly what the bar shows');
      expect(held, closeTo(0.5, 0.01));
      await d.hide();
      expect(d.commands.seeks.length, 1);
    });

    testWidgets('Holds until confirmed; an old position does not count', (
      t,
    ) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await d.show();
      await (await d.drag(0.1, [0.5])).up();
      await t.pump(const Duration(milliseconds: 300));
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await t.pump();
      expect(d.bar, closeTo(0.5, 0.01), reason: 'stale report');
      d.report(player(position: const Duration(seconds: 51), playing: false));
      await t.pump();
      expect(d.bar, closeTo(0.51, 1e-6), reason: 'confirmed');
      await d.hide();
    });

    testWidgets('Without confirmation the bar returns after a second', (
      t,
    ) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await d.show();
      await (await d.drag(0.1, [0.5])).up();
      await t.pump(const Duration(milliseconds: 990));
      expect(d.bar, closeTo(0.5, 0.01));
      await t.pump(const Duration(milliseconds: 20));
      expect(d.bar, closeTo(0.1, 1e-6));
      expect(d.commands.seeks.length, 1);
      await d.hide();
    });

    testWidgets('A second drag replaces the first one\'s wait', (t) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await d.show();
      await (await d.drag(0.1, [0.5])).up();
      await t.pump(const Duration(milliseconds: 600));
      final second = await d.drag(0.5, [0.7, 0.8]);
      // The first drag's second ends here and must not drop the finger.
      await t.pump(const Duration(milliseconds: 800));
      expect(d.bar, closeTo(0.8, 0.01));
      await second.up();
      await t.pump();
      expect(d.commands.seeks.length, 2);
      await d.hide();
    });

    testWidgets('Letting go at the end stops short of it', (t) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10)));
      await d.show();
      await (await d.drag(0.1, [0.9, 1.2])).up();
      await t.pump();
      expect(d.commands.seeks, ['seek 99000']);
      expect(d.bar, closeTo(0.99, 1e-6));
      await d.hide();
    });

    testWidgets('A track change in the middle cancels the drag', (t) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 10), playing: false));
      await d.show();
      final g = await d.drag(0.1, [0.5]);
      d.report(
        player(
          id: 'track-2',
          position: const Duration(seconds: 3),
          playing: false,
        ),
      );
      await t.pump();
      expect(d.bar, closeTo(0.03, 1e-6));
      await g.moveTo(d.on(0.7));
      await t.pump();
      expect(d.bar, closeTo(0.03, 1e-6), reason: 'the rest is ignored');
      await g.up();
      await t.pump();
      expect(d.commands.seeks, isEmpty);
      // The next drag works on the new track.
      await (await d.drag(0.03, [0.4])).up();
      expect(d.commands.seeks.length, 1);
      await d.hide();
    });

    testWidgets('A key press is one seek, and no seeking means no drag', (
      t,
    ) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 50), playing: false));
      await d.show();
      Focus.of(
        t.element(
          find
              .descendant(
                of: find.byType(PositionBar),
                matching: find.byType(GestureDetector),
              )
              .first,
        ),
      ).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(d.commands.seeks.length, 1);
      d.report(player(canSeek: false, playing: false));
      await t.pump();
      await t.pump();
      expect(d.track, findsNothing);
      await d.hide();
    });

    test('Target stays inside the track', () {
      const minute = Duration(minutes: 1);
      expect(seekTarget(minute, 0.5), const Duration(seconds: 30));
      expect(seekTarget(minute, 1), const Duration(seconds: 59));
      expect(seekTarget(minute, -1), Duration.zero);
      expect(seekTarget(const Duration(milliseconds: 500), 1), Duration.zero);
    });
  });

  group('Lyrics', () {
    testWidgets('Each line changes at its own instant, with uneven frames', (
      t,
    ) async {
      final s = Stage(t);
      await s.play(Duration.zero);
      final start = s.now();
      await s.run(const Duration(seconds: 56));
      final seen = s.changes.where((c) => c.line >= 0).toList();
      expect(
        [for (final c in seen) c.line],
        [for (var i = 0; i < example.length; i++) i],
      );
      var worst = Duration.zero;
      for (final c in seen) {
        final error = c.at.difference(start) - example[c.line].time;
        expect(
          error,
          greaterThanOrEqualTo(Duration.zero),
          reason: 'never early',
        );
        if (error > worst) worst = error;
      }
      // Recorded in the log as the measured result.
      debugPrint('Lyrics: ${seen.length} lines, worst error $worst');
      expect(worst, lessThanOrEqualTo(const Duration(milliseconds: 50)));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Pause, seek, repeat and track change keep it exact', (
      t,
    ) async {
      final s = Stage(t);
      final errors = <Duration>[];
      Future<void> expectNext(Duration from) async {
        final start = s.now();
        s.changes.clear();
        await s.run(const Duration(milliseconds: 1500));
        final next = example.indexWhere((l) => l.time > from);
        final change = s.changes.firstWhere((c) => c.line == next);
        final error = change.at.difference(start) - (example[next].time - from);
        errors.add(error);
        expect(error.inMilliseconds, inInclusiveRange(0, 50));
      }

      const ten = Duration(seconds: 10);
      await s.play(ten);
      await expectNext(ten);
      // Pause: nothing moves, however long.
      const paused = Duration(milliseconds: 11500);
      await s.play(paused, playing: false);
      final line = s.shown;
      s.changes.clear();
      await s.run(const Duration(seconds: 20));
      expect((s.changes.length, s.shown), (0, line));
      await s.play(paused);
      await expectNext(paused);
      // Seek forward, then back.
      for (final to in const [
        Duration(seconds: 40),
        Duration(milliseconds: 3210),
      ]) {
        await s.play(to);
        expect(s.shown, example.lastIndexWhere((line) => line.time <= to));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(s.shown, example.lastIndexWhere((line) => line.time <= to));
        await s.play(to);
        await expectNext(to);
      }
      // The same track starts over after its end.
      await s.play(const Duration(milliseconds: 59900));
      await s.run(const Duration(seconds: 1));
      expect(s.shown, example.length - 1);
      await s.play(Duration.zero);
      expect(s.shown, -1);
      await expectNext(Duration.zero);
      await s.play(const Duration(seconds: 5), id: 'track-2');
      await expectNext(const Duration(seconds: 5));
      debugPrint('Lyrics after pause, seek, repeat, change: $errors');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('No frame clock while paused or after the track ends', (
      t,
    ) async {
      final s = Stage(t);
      await s.play(const Duration(seconds: 12), playing: false);
      await t.pump(const Duration(seconds: 1));
      expect(t.binding.hasScheduledFrame, false);
      final before = s.shown;
      await s.run(const Duration(seconds: 20));
      expect(s.shown, before);
      await s.play(const Duration(seconds: 60));
      await t.pump(const Duration(seconds: 1));
      expect(t.binding.hasScheduledFrame, false);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'Seek derives offset immediately; reduced motion has no growth',
      (t) async {
        final s = Stage(t);
        await s.play(const Duration(seconds: 20));
        final before = s.offset;
        await s.play(const Duration(seconds: 30));
        expect(s.offset, s.painter.scene.offsetAt(30000));
        expect(s.offset, greaterThan(before));
        await s.play(const Duration(seconds: 20), still: true);
        expect(s.painter.scene.reduced, true);
        expect(s.offset, s.painter.scene.offsetAt(20000));
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets('A manual scroll pauses following, which returns by itself', (
      t,
    ) async {
      final s = Stage(t);
      await s.play(const Duration(seconds: 20));
      await t.pump();
      Finder button() => base.pressable('Follow lyrics');
      expect(button(), findsNothing);
      await t.drag(find.byType(LyricsViewport), const Offset(0, 300));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(button(), findsOneWidget);
      final manual = s.offset;
      await s.run(const Duration(seconds: 3));
      expect(s.offset, manual, reason: 'lines go on, the view stays');
      await s.run(const Duration(seconds: 2));
      expect(button(), findsNothing);
      expect(s.offset, greaterThan(manual));
      // The mouse wheel counts too, and the button returns at once.
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: t.getCenter(find.byType(LyricsViewport)),
          scrollDelta: const Offset(0, -200),
        ),
      );
      await t.pump();
      expect(button(), findsOneWidget);
      await t.tap(button());
      await t.pump();
      expect(button(), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('Players', () {
    testWidgets('Prefers Spotify once, and a manual switch holds', (t) async {
      final d = Desk(t);
      final a = player();
      final b = player(service: spotify);
      d.report(a);
      d.c.read(playerList.notifier).update([a]);
      await d.show();
      expect(d.commands.sent, isEmpty);
      d.c.read(playerList.notifier).update([a, b]);
      await t.pump();
      await t.pump();
      expect(d.commands.sent, ['choose $spotify']);
      d.report(b);
      d.c.read(playerList.notifier).update([b, a]);
      await t.pump();
      await t.pump();
      expect(d.commands.sent.length, 1, reason: 'asked once');
      await d.pick(browser);
      expect(d.commands.sent.last, 'choose $browser');
      d.c.read(playerList.notifier).update([a, b]);
      await t.pump();
      await t.pump();
      expect(d.commands.sent.length, 2, reason: 'the pick holds');
      // The picked player closes: Spotify again.
      d.c.read(playerList.notifier).update([b]);
      await t.pump();
      await t.pump();
      expect(d.commands.sent.last, 'choose $spotify');
      await d.hide();
    });

    group('While the sidebar is closed', () {
      final a = player();
      final b = player(service: spotify);

      testWidgets('Spotify that closes and comes back is preferred again', (
        t,
      ) async {
        final d = Surface(t);
        d.report(a);
        await d.show();
        await d.players([a, b]);
        await d.open();
        expect(d.commands.sent, ['choose $spotify']);
        await d.close();
        await d.players([a]);
        await d.players([a, b]);
        expect(d.commands.sent.length, 1, reason: 'closed: no commands');
        await d.open();
        expect(d.commands.sent, ['choose $spotify', 'choose $spotify']);
        await d.hide();
      });

      testWidgets('The same holds while the surface is hidden', (t) async {
        final d = Surface(t);
        await d.show();
        await d.players([a, b]);
        await d.open();
        await d.close();
        d.active.value = false;
        await t.pump();
        await d.players([a]);
        await d.players([a, b]);
        d.active.value = true;
        await t.pump();
        await d.open();
        expect(d.commands.sent, ['choose $spotify', 'choose $spotify']);
        await d.hide();
      });

      testWidgets('A picked player that closes and comes back is forgotten', (
        t,
      ) async {
        final d = Surface(t);
        await d.show();
        await d.players([a, b]);
        await d.open();
        await d.pick(browser);
        expect(d.commands.sent.last, 'choose $browser');
        await d.close();
        await d.players([b]);
        await d.players([a, b]);
        expect(d.commands.sent.length, 2, reason: 'closed: no commands');
        await d.open();
        expect(d.commands.sent.length, 3);
        expect(d.commands.sent.last, 'choose $spotify');
        await d.hide();
      });

      testWidgets('A pick whose player keeps running still holds', (t) async {
        final d = Surface(t);
        await d.show();
        await d.players([a, b]);
        await d.open();
        await d.pick(browser);
        await d.close();
        await d.players([a]);
        await d.players([b, a]);
        await d.open();
        expect(d.commands.sent, ['choose $spotify', 'choose $browser']);
        await d.hide();
      });

      testWidgets('A choice made in Denial holds when the sidebar opens', (
        t,
      ) async {
        final d = Surface(t);
        await d.show();
        await d.players([a, b]);
        await d.open();
        d.report(b);
        await d.close();
        // Denial's own controls move the shell to the browser.
        d.report(a);
        await d.players([b, a]);
        await d.open();
        await d.close();
        await d.open();
        expect(d.commands.sent, ['choose $spotify']);
        await d.hide();
      });

      testWidgets('No timer, command or lyrics request, even with consent', (
        t,
      ) async {
        final previous = HttpOverrides.current;
        final network = NoNetwork();
        HttpOverrides.global = network;
        addTearDown(() => HttpOverrides.global = previous);
        var timers = 0;
        await runZoned(
          () async {
            final d = Surface(t);
            d.c
                .read(shellSettingsProvider.notifier)
                .setPluginOption(onlineLyrics.id, true);
            d.report(b);
            await d.show();
            for (var i = 1; i < 5; i++) {
              await d.players(i.isEven ? [a] : [a, b]);
              d.report(player(service: spotify, id: 'track-$i'));
              await t.pump(const Duration(seconds: 30));
              expect(t.binding.hasScheduledFrame, false);
            }
            expect(d.commands.sent, isEmpty);
            expect(network.asked, 0);
            expect(timers, 0);
            // The same counters do see the open page.
            await d.open();
            expect(network.asked, greaterThan(0));
            expect(timers, greaterThan(0));
            await d.hide();
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, f) {
              // Riverpod passes on a new player list with a zero wait.
              if (duration > Duration.zero) timers++;
              return parent.createTimer(zone, duration, f);
            },
            createPeriodicTimer: (self, parent, zone, period, f) {
              timers++;
              return parent.createPeriodicTimer(zone, period, f);
            },
          ),
        );
      });
    });

    test('Spotify is the application, not a page that mentions it', () {
      expect(isSpotify(player(service: spotify)), true);
      expect(isSpotify(player(service: '$spotify.instance42')), true);
      expect(isSpotify(player()), false);
      expect(isSpotify(player(service: '${spotify}ish')), false);
      final choice = PlayerChoice();
      final list = [player(), player(service: spotify)];
      expect(choice.prefer(list), spotify);
      expect(choice.prefer(list), null);
      expect(choice.prefer([player()]), null);
      expect(choice.prefer(list), spotify, reason: 'Spotify came back');
    });

    testWidgets('Reads the position again after a change and a silent repeat', (
      t,
    ) async {
      final d = Desk(t);
      final s = player(service: spotify, position: const Duration(seconds: 98));
      d.report(s);
      d.c.read(playerList.notifier).update([s]);
      await d.show();
      d.commands.sent.clear();
      // The track ends and the player says nothing.
      await t.pump(const Duration(milliseconds: 2005));
      await t.pump(const Duration(milliseconds: 500));
      expect(d.commands.sent, ['choose $spotify']);
      await t.pump(const Duration(seconds: 30));
      expect(d.commands.sent.length, 1, reason: 'no polling');
      d.report(player(service: spotify, id: 'track-2'));
      await t.pump(const Duration(milliseconds: 500));
      expect(d.commands.sent.length, 2);
      expect(d.commands.seeks, isEmpty);
      await d.hide();
    });

    testWidgets('Reads the position again after every seek', (t) async {
      final d = Desk(t);
      final s = player(service: spotify, position: const Duration(seconds: 50));
      d.report(s);
      d.c.read(playerList.notifier).update([s]);
      await d.show();
      d.commands.sent.clear();
      // Spotify announces the first jump to a place, but not a repeat of it.
      for (var i = 0; i < 2; i++) {
        await (await d.drag(0.5, [0.0])).up();
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(d.commands.sent, [
        'seek 1000',
        'choose $spotify',
        'seek 1000',
        'choose $spotify',
      ]);
      await d.hide();
    });

    testWidgets('A player this plugin did not choose is never pinned', (
      t,
    ) async {
      final d = Desk(t);
      d.report(player(position: const Duration(seconds: 99)));
      await d.show();
      await t.pump(const Duration(seconds: 3));
      d.report(player(id: 'track-2'));
      await t.pump(const Duration(seconds: 1));
      expect(d.commands.sent, isEmpty);
      await d.hide();
    });
  });

  group('Lyrics are for Spotify only', () {
    /// Requests in order, each answered when the test says so.
    late List<({Uri uri, Completer<LyricsResponse> gate, http.FakeTransport t})>
    asked;
    Desk desk(WidgetTester t, {bool consent = true}) {
      asked = [];
      final d = Desk(
        t,
        client: LyricsClient(
          transport: () {
            late final http.FakeTransport transport;
            return transport = http.FakeTransport((uri) {
              final gate = Completer<LyricsResponse>();
              asked.add((uri: uri, gate: gate, t: transport));
              return gate.future;
            });
          },
        ),
      );
      d.c
          .read(shellSettingsProvider.notifier)
          .setPluginOption(onlineLyrics.id, consent);
      return d;
    }

    String title(int i) => asked[i].uri.queryParameters['track_name']!;
    void nothing() {
      expect(find.text('Lyrics'), findsNothing);
      expect(find.text('Turn on'), findsNothing);
      expect(find.textContaining('LRCLIB'), findsNothing);
      expect(find.textContaining('yrics'), findsNothing);
      expect(find.byType(LyricsViewport), findsNothing);
      expect(find.text('Return to current line'), findsNothing);
    }

    for (final consent in [true, false]) {
      testWidgets('Another player shows and asks nothing, consent $consent', (
        t,
      ) async {
        final d = desk(t, consent: consent);
        d.report(player());
        await d.show();
        for (var i = 2; i < 6; i++) {
          d.report(player(id: 'track-$i'));
          await t.pump(const Duration(seconds: 1));
          nothing();
        }
        expect(find.text('Song track-5'), findsOneWidget);
        expect(asked, isEmpty);
        await d.hide();
      });
    }

    testWidgets('Spotify, another player, Spotify: the right lyrics', (
      t,
    ) async {
      final d = desk(t);
      d.report(player(service: spotify, position: const Duration(seconds: 5)));
      await d.show();
      asked[0].gate.complete(http.reply(200, text: 'First words'));
      await r.settle(t);
      expect(lyric('First words'), findsOneWidget);
      d.report(player(id: 'video'));
      await r.settle(t);
      nothing();
      expect(lyric('First words'), findsNothing);
      d.report(player(service: spotify, id: 'track-2'));
      await r.settle(t);
      expect(asked.length, 2, reason: 'nothing for the other player');
      expect(title(1), 'Song track-2');
      asked[1].gate.complete(http.reply(200, text: 'Second words'));
      await r.settle(t);
      expect(lyric('First words'), findsNothing);
      expect(lyric('Second words'), findsOneWidget);
      // The first track again, from memory, at the line being sung.
      d.report(player(service: spotify, position: const Duration(seconds: 5)));
      await r.settle(t);
      expect(asked.length, 2);
      expect(d.model.lyrics!.lines.single.text, 'First words');
      await d.hide();
    });

    testWidgets('A reply that comes after the switch never appears', (t) async {
      final d = desk(t);
      d.report(player(service: spotify));
      await d.show();
      expect(asked.length, 1);
      d.report(player(id: 'video'));
      await r.settle(t);
      expect(asked[0].t.closed, true, reason: 'the search is cancelled');
      asked[0].gate.complete(http.reply(200, text: 'Late words'));
      await r.settle(t);
      nothing();
      expect(lyric('Late words'), findsNothing);
      await d.hide();
    });

    testWidgets('Nor when Spotify is back on another track', (t) async {
      final d = desk(t);
      d.report(player(service: spotify));
      await d.show();
      d.report(player(id: 'video'));
      await r.settle(t);
      d.report(player(service: spotify, id: 'track-2'));
      await r.settle(t);
      expect(asked.length, 2);
      asked[0].gate.complete(http.reply(200, text: 'Late words'));
      await r.settle(t);
      expect(lyric('Late words'), findsNothing);
      asked[1].gate.complete(http.reply(200, text: 'Right words'));
      await r.settle(t);
      expect(lyric('Right words'), findsOneWidget);
      expect(lyric('Late words'), findsNothing);
      await d.hide();
    });

    testWidgets('Lyrics without times are plain text that follows nothing', (
      t,
    ) async {
      final d = desk(t);
      d.report(player(service: spotify));
      await d.show();
      asked[0].gate.complete(
        LyricsResponse(
          200,
          Stream.value(
            utf8.encode(
              jsonEncode({'plainLyrics': 'One\nTwo', 'syncedLyrics': null}),
            ),
          ),
        ),
      );
      await r.settle(t);
      expect(asked.length, 2, reason: 'one search for real word times');
      asked[1].gate.complete(http.json(200, []));
      await r.settle(t);
      expect(find.text('One\nTwo'), findsOneWidget);
      expect(find.byType(LyricsViewport), findsNothing);
      expect(find.text('Return to current line'), findsNothing);
      await d.hide();
    });
  });

  testWidgets('Without consent no request ever starts', (t) async {
    var transports = 0;
    final d = Desk(
      t,
      client: LyricsClient(
        transport: () {
          transports++;
          return http.FakeTransport((_) async => http.reply(200));
        },
      ),
    );
    expect(d.c.read(shellSettingsProvider).plugins.values, isEmpty);
    expect(onlineLyrics.initial, false);
    d.report(player(service: spotify));
    await d.show();
    for (var i = 2; i < 6; i++) {
      d.report(player(service: spotify, id: 'track-$i'));
      await t.pump(const Duration(seconds: 2));
    }
    await (await d.drag(0.1, [0.5])).up();
    await t.pump(const Duration(seconds: 2));
    expect(find.text('Turn on'), findsOneWidget);
    expect(transports, 0);
    await t.tap(find.text('Turn on'));
    await t.pump();
    expect(transports, 1, reason: 'only after the button');
    await d.hide();
  });
}
