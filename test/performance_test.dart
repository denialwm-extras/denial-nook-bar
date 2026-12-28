// SPDX-License-Identifier: GPL-3.0-only
// What a change builds and paints, and what is left when the sidebar is closed.
import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/denial_profile.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/lyrics.dart';
import 'package:licorice_nook_bar/media_section.dart';
import 'package:licorice_nook_bar/tasks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'lyrics_transport_test.dart' as http;
import 'media_test.dart' as m;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

class Level extends Notifier<double> {
  @override
  double build() => .3;
  void set(double value) => state = value;
}

final level = NotifierProvider<Level, double>(Level.new);
final sound = Provider<double>((ref) => ref.watch(level));
final unmuted = Provider<bool>((_) => false);

class Light extends DisplayBrightnessController {
  @override
  DisplayBrightnessState build() =>
      const DisplayBrightnessState(levels: {1: .3, 2: .5}, loading: {});
  @override
  void setLevel(DisplayOutput output, double value) =>
      state = DisplayBrightnessState(
        levels: {...state.levels, output.monitorId: value},
        loading: const {},
      );
  @override
  void commitLevel(DisplayOutput output, double value) =>
      setLevel(output, value);
}

class Services extends m.Services {
  Services(super.log, this.container);
  final ProviderContainer container;
  @override
  get volume => sound;
  @override
  get muted => unmuted;
  @override
  void beginVolumeInteraction() {}
  @override
  void setVolume(double value) => container.read(level.notifier).set(value);
  @override
  void commitVolume(double value) => setVolume(value);
}

const cards = {
  'HeaderCard',
  'LevelSlider',
  'QuickButtons',
  'NotificationsCard',
  'PlayerCard',
  'SidebarFooter',
};

/// The card that [element] is or is in, or 'page'.
String cardOf(Element element) {
  String? name(Element e) {
    final type = '${e.widget.runtimeType}';
    return cards.contains(type) ? type : null;
  }

  var found = name(element);
  if (found == null) {
    element.visitAncestorElements((e) => (found = name(e)) == null);
  }
  return found ?? 'page';
}

/// How many widgets each card builds and paints during [run].
Future<({Map<String, int> builds, Map<String, int> paints})> count(
  Future<void> Function() run,
) async {
  final builds = <String, int>{}, paints = <String, int>{};
  void add(Map<String, int> to, Element e) =>
      to.update(cardOf(e), (n) => n + 1, ifAbsent: () => 1);
  debugOnRebuildDirtyWidget = (e, _) => add(builds, e);
  debugOnProfilePaint = (o) {
    if (o.debugCreator case DebugCreator(:final element) when element.mounted) {
      add(paints, element);
    }
  };
  try {
    await run();
  } finally {
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
  }
  return (builds: builds, paints: paints);
}

final opener = find.byWidgetPredicate(
  (w) => w is Pressable && w.label.endsWith('Open calendar, tasks and timer'),
);

void main() {
  setUpAll(base.loadReviewFonts);

  late ProviderContainer c;
  late DateTime Function() now;

  MprisPlaybackState song({int ms = 0, bool playing = true}) => m.player(
    service: m.spotify,
    id: 'track-1',
    position: Duration(milliseconds: ms),
    playing: playing,
    at: now(),
  );

  Future<void> frames(WidgetTester t, int ms, [int step = 16]) async {
    for (var at = 0; at < ms; at += step) {
      await t.pump(Duration(milliseconds: step));
    }
  }

  /// Two monitors with a sidebar and an edge each, and a song that plays.
  Future<void> show(WidgetTester t, {bool open = true}) async {
    now = t.binding.clock.now;
    const size = Size(520, 960);
    final displays = r.screenLayout(size, scale: 1.5);
    final other = r.environment(2);
    c = ProviderContainer(
      overrides: [
        ...base.contain(
          network: network(networks: [wifi('Test', connected: true)]),
        ),
        mediaClockProvider.overrideWithValue(now),
        wallClockProvider.overrideWithValue(now),
        shellSettingsProvider.overrideWith(r.MutableSettings.new),
        shellSettingsSyncStatusProvider.overrideWith(r.Ready.new),
        shortcutConfigurationProvider.overrideWith(r.Shortcuts.new),
        desktopNotificationsProvider.overrideWith(
          () => FakeNotifications([for (var i = 1; i < 6; i++) message(i)]),
        ),
        displayBrightnessProvider.overrideWith(Light.new),
        displayLayoutProvider.overrideWith(
          () => r.FixedLayout(
            DisplayLayout(
              epoch: 0,
              globalOrigin: Offset.zero,
              logicalSize: displays.logicalSize,
              pixelSize: displays.pixelSize,
              engineScale: 1.5,
              tickerMonitorId: 1,
              systemBarMonitorId: 1,
              systemBarSide: PanelEdge.top,
              systemBarThickness: 0,
              outputs: [displays.outputs.single, other.output],
            ),
          ),
        ),
        microphonesProvider.overrideWith(base.Microphones.new),
        audioDevicesProvider.overrideWith(base.Devices.new),
        appAudioProvider.overrideWith(base.Streams.new),
        bluetoothProvider.overrideWith(() => FakeBluetooth(bluetooth())),
        sessionPowerProvider.overrideWith(r.Power.new),
        denialProfileProvider.overrideWith((_) => base.profile()),
        userAppWindowsProvider.overrideWith((ref) => ref.watch(r.windows)),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(sidebar.close);
    t.view.devicePixelRatio = 1.5;
    t.view.physicalSize = size * 1.5;
    addTearDown(t.view.reset);
    c.read(r.media.notifier).update(song());
    final services = Services(m.Commands(), c);
    await t.pumpWidget(
      r.app(
        c,
        Stack(
          fit: StackFit.expand,
          children: [
            for (final environment in [r.screenEnvironment(displays), other])
              for (final view in [SidebarView.new, SidebarEdgeView.new])
                view(
                  surface: ShellSurfaceContext(
                    environment: environment,
                    events: const Stream.empty(),
                    services: services,
                  ),
                ),
          ],
        ),
        size: size,
        dpr: 1.5,
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    if (open) {
      sidebar.open(1);
      await r.settle(t);
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  for (final (label, read) in [
    ('Volume', () => c.read(level)),
    ('Brightness', () => c.read(displayBrightnessProvider).levels[1]!),
  ]) {
    testWidgets('Dragging $label builds and paints the levels only', (t) async {
      await show(t);
      final slider = t.getRect(
        find.byWidgetPredicate((w) => w is LevelSlider && w.label == label),
      );
      final hand = await t.startGesture(
        Offset(slider.left + slider.width * .4, slider.center.dy),
      );
      await hand.moveBy(const Offset(4, 0));
      // The first press also hides the keyboard's focus ring.
      await frames(t, 320);
      final moved = await count(() async {
        for (var i = 0; i < 20; i++) {
          await hand.moveBy(const Offset(4, 0));
          await t.pump(const Duration(milliseconds: 16));
        }
      });
      await hand.up();
      await frames(t, 320);
      expect(read(), greaterThan(.5));
      // The page has what is around the slider, and its bubble.
      for (final seen in [moved.builds, moved.paints]) {
        expect(seen.keys.toSet().difference({'LevelSlider', 'page'}), isEmpty);
      }
    });
  }

  testWidgets('A second of music lays out and paints its bar only', (t) async {
    await show(t);
    final passed = await count(() => frames(t, 5000));
    expect(passed.builds.keys, {'PlayerCard'});
    expect(passed.paints.keys, {'PlayerCard'});
    // The whole card is over fifty.
    expect(passed.paints['PlayerCard']! / 5, lessThan(20));
  });

  testWidgets('A pause builds the player only', (t) async {
    await show(t);
    final paused = await count(() async {
      c.read(r.media.notifier).update(song(ms: 2000, playing: false));
      await frames(t, 400);
    });
    expect(
      paused.builds.keys.toSet().difference({'PlayerCard', 'page'}),
      isEmpty,
    );
  });

  testWidgets('A running timer builds its dial only', (t) async {
    await show(t);
    c.read(r.media.notifier).update(song(playing: false));
    await t.tap(opener);
    await r.settle(t);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(base.pressable('Timer'));
    await r.settle(t);
    await t.tap(base.pressable('Start'));
    await r.settle(t);
    final ran = await count(() => frames(t, 5000));
    await t.tap(base.pressable('Pause'));
    await t.pump();
    expect(ran.builds.keys, {'SidebarFooter'});
    // The whole card is about a hundred.
    expect(ran.builds['SidebarFooter']! / 5, lessThan(50));
  });

  testWidgets('Opening the footer moves the other cards, unbuilt', (t) async {
    await show(t);
    // The first press also hides the keyboard's focus ring.
    await t.tap(opener);
    await frames(t, 500);
    await t.tap(base.pressable('Close calendar, tasks and timer'));
    await frames(t, 500);
    await t.tap(opener);
    await t.pump();
    final opened = await count(() => frames(t, 250));
    expect(opened.builds.keys, isNot(contains('HeaderCard')));
    expect(opened.builds.keys, isNot(contains('LevelSlider')));
    expect(opened.builds.keys, isNot(contains('QuickButtons')));
  });

  for (final open in [false, true]) {
    testWidgets('Windows that come and go build no card, open $open', (
      t,
    ) async {
      await show(t, open: open);
      c.read(r.media.notifier).update(song(playing: false));
      await frames(t, 500);
      final changed = await count(() async {
        for (var i = 0; i < 10; i++) {
          c.read(r.windows.notifier).update([
            for (var w = 0; w <= i % 3; w++) r.window(monitor: 1, workspace: i),
          ]);
          await t.pump(const Duration(milliseconds: 16));
        }
      });
      expect(changed.builds.keys.toSet().difference({'page'}), isEmpty);
      // One provider scope per change and window list, and no view.
      expect(changed.builds['page'] ?? 0, lessThanOrEqualTo(20));
      expect(changed.paints, isEmpty);
    });
  }

  testWidgets('Closed, nothing runs by itself', (t) async {
    final timers = <Timer>[];
    Timer keep(Timer timer) {
      timers.add(timer);
      return timer;
    }

    await runZoned(
      () async {
        await show(t);
        await t.tap(opener);
        await r.settle(t);
        await t.pump(const Duration(seconds: 3));
        expect(timers.where((timer) => timer.isActive), isNotEmpty);
        sidebar.close();
        await r.settle(t);
        await t.pump(const Duration(seconds: 1));
        expect(timers.where((timer) => timer.isActive), isEmpty);
        timers.clear();
        for (var i = 0; i < 600; i++) {
          expect(t.binding.hasScheduledFrame, false);
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(timers, isEmpty);
        expect(t.binding.transientCallbackCount, 0);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (_, parent, zone, duration, run) =>
            keep(parent.createTimer(zone, duration, run)),
        createPeriodicTimer: (_, parent, zone, duration, run) =>
            keep(parent.createPeriodicTimer(zone, duration, run)),
      ),
    );
  });

  test('Lyrics are kept for the last twenty songs', () async {
    var asked = 0;
    final client = LyricsClient(
      transport: () => http.FakeTransport((_) async {
        asked++;
        return http.reply(200);
      }),
    );
    Future<void> song(int i) => http.fetch(client, title: 'Song $i');
    for (var i = 0; i < 20; i++) {
      await song(i);
    }
    await song(0);
    expect(asked, 20);
    await song(20);
    expect(asked, 21);
    await song(20);
    await song(19);
    expect(asked, 21);
    await song(0);
    expect(asked, 22);
  });
}
