// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:licorice_nook_bar/cable.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/denial_profile.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/header.dart';
import 'package:licorice_nook_bar/lyrics.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class Settings extends ShellSettingsController {
  @override
  ShellSettings build() => const ShellSettings();
}

class Notifications extends DesktopNotificationsController {
  @override
  DesktopNotificationsState build() => const DesktopNotificationsState();
}

class Brightness extends DisplayBrightnessController {
  @override
  DisplayBrightnessState build() =>
      const DisplayBrightnessState(levels: {1: 0.68}, loading: {});
}

class Layout extends DisplayLayoutController {
  @override
  DisplayLayout? build() => DisplayLayout.fallback(const Size(1280, 900), 1);
}

class Microphones extends MicrophonesController {
  @override
  AudioInputState? build() => const AudioInputState(
    level: 0.44,
    muted: false,
    devices: [],
    recordings: [],
  );
}

class Devices extends AudioDevicesController {
  @override
  AudioDevicesState build() => const AudioDevicesState.initial();
  @override
  Future<void> refresh() async {}
}

class Streams extends AppAudioController {
  @override
  AppAudioState build() => const AppAudioState.initial();
  @override
  Future<void> refresh() async {}
}

class Wallpaper extends WallpaperController {
  @override
  WallpaperExperienceState build() => WallpaperExperienceState.initial();
}

/// The captures were made when the name was still a fixed one.
Stream<DenialProfile> profile([String photo = '']) =>
    Stream.value((name: 'Test person', photo: photo));

/// Nothing in a test reads this computer's files or its clock.
List<Override> contain({
  RuntimePaths? paths,
  Future<Duration?> Function()? uptime,
  NetworkSnapshot? network,
  Stream<CableState>? cable,
  CaptureWorld? capture,
}) => [
  networkConnectivityProvider.overrideWith(() => FakeNetwork(network)),
  cableProvider.overrideWith((_) => cable ?? Stream.value(const CableState())),
  airplaneModeProvider.overrideWith(FakeAirplane.new),
  desktopPowerModesProvider.overrideWith(FakePower.new),
  powerProfileServiceProvider.overrideWithValue(const FakeProfiles()),
  wallpaperControllerProvider.overrideWith(Wallpaper.new),
  runtimePathsProvider.overrideWithValue(
    paths ??
        RuntimePaths(environment: const {'HOME': '/nonexistent/sidebar-test'}),
  ),
  uptimeReaderProvider.overrideWithValue(
    uptime ?? () async => const Duration(hours: 4, minutes: 4, seconds: 9),
  ),
  ...captureFakes(capture ?? CaptureWorld()),
];

List<Override> captureFakes(CaptureWorld world) => [
  captureProgramsProvider.overrideWith(
    (_) async =>
        (grim: world.grim, slurp: world.slurp, recorder: world.recorder),
  ),
  captureToolsProvider.overrideWithValue(world),
  recorderProvider.overrideWithValue(world),
  folderPickerProvider.overrideWithValue(world),
  captureNoticesProvider.overrideWithValue(world),
  folderOpenerProvider.overrideWithValue(world.openFolder),
  panelHiderProvider.overrideWithValue(world.hide),
];

class Bluetooth extends BluetoothController {
  @override
  BluetoothState build() => BluetoothState(
    serviceAvailable: false,
    available: false,
    adapterName: '',
    powered: false,
    discovering: false,
    pairable: false,
    devices: [],
    initializing: false,
    refreshing: false,
    scanning: false,
    powerChanging: false,
    busyDevices: {},
    pairingRequest: null,
  );
}

class Power extends SessionPowerController {
  @override
  SessionPowerState build() => SessionPowerState.initial();
}

final volume = Provider<double>((_) => 0.65);
final available = Provider<bool>((_) => true);

final mediaState = Provider<AsyncValue<MprisPlaybackState>>(
  (_) => AsyncData(
    MprisPlaybackState(
      serviceName: 'org.mpris.MediaPlayer2.spotify',
      identity: 'Synthetic player',
      title: 'Synthetic test track',
      artists: ['Test artist'],
      album: 'Test album',
      artUrl: '',
      length: const Duration(minutes: 3),
      position: const Duration(seconds: 42),
      observedAt: DateTime.fromMillisecondsSinceEpoch(0),
      status: MprisPlaybackStatus.paused,
      canGoNext: true,
      canGoPrevious: true,
      canPlay: true,
      canPause: true,
      trackId: 'synthetic',
      canSeek: true,
    ),
  ),
);
final playersState = Provider<AsyncValue<List<MprisPlaybackState>>>(
  (_) => const AsyncData([]),
);

class Commands implements MediaCommands {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError('Unexpected command');
}

final commandsState = Provider<MediaCommands>((_) => Commands());

class Services implements ShellServices {
  @override
  get media => mediaState;
  @override
  get mediaPlayers => playersState;
  @override
  get mediaCommands => commandsState;
  @override
  get volume => volumeProvider;
  @override
  get volumeAvailable => available;
  @override
  get muted => available;
  @override
  void setVolume(double v) {}
  @override
  void commitVolume(double v) {}
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected service ${i.memberName}');
}

final volumeProvider = volume;

/// The button that a screen reader calls [label].
Finder pressable(String label) =>
    find.byWidgetPredicate((w) => w is Pressable && w.label == label);

/// The tooltip that says [message]. `find.byTooltip` looks for Flutter's own
/// Tooltip, not material_ui's, so it never finds one here.
Finder hint(String message) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == message);

Future<void> loadReviewFonts() async {
  var root = Platform.environment['SIDEBAR_FONT_ROOT'];
  if (root == null) {
    final file = File('.dart_tool/package_config.json');
    final config =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final flutter = (config['packages'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['name'] == 'flutter');
    final package = Directory.fromUri(
      file.absolute.uri.resolve(flutter['rootUri'] as String),
    );
    root = '${package.parent.parent.path}/bin/cache/artifacts/material_fonts';
  }
  {
    final data = ByteData.sublistView(
      await File('$root/Roboto-Regular.ttf').readAsBytes(),
    );
    for (final family in ['Ahem', 'Roboto', 'sans-serif', 'Noto Sans']) {
      await (FontLoader(family)..addFont(Future.value(data))).load();
    }
    final icons = ByteData.sublistView(
      await File('$root/MaterialIcons-Regular.otf').readAsBytes(),
    );
    await (FontLoader('MaterialIcons')..addFont(Future.value(icons))).load();
  }
}

void main() {
  setUpAll(loadReviewFonts);
  test(
    'Global fullscreen hides only when opted in and restores open state',
    () {
      for (final opened in [false, true]) {
        for (final locked in [false, true]) {
          for (final hide in [false, true]) {
            for (final fullscreen in [false, true]) {
              expect(
                sidebarVisible(
                  opened: opened,
                  locked: locked,
                  hide: hide,
                  fullscreen: fullscreen,
                ),
                opened && !locked && !(hide && fullscreen),
              );
            }
          }
        }
      }
      final state = SidebarState()..open(2);
      expect(state.opened, true);
      sidebarVisible(
        opened: state.opened,
        locked: false,
        hide: true,
        fullscreen: true,
      );
      expect(state.opened, true);
      state.close();
      expect(state.opened, false);
    },
  );
  test('Consent defaults off and actions have distinct IDs', () {
    expect(onlineLyrics.initial, false);
    expect(
      {
        const OpenSidebar().id,
        const CloseSidebar().id,
        const ToggleSidebar().id,
      }.length,
      3,
    );
  });
  test('LRC parses synthetic repeated timestamps and orders lines', () {
    final lines = parseLrc(
      '[00:02.50][00:01.00]Synthetic test line\n[meta:value]',
    );
    expect(lines.length, 2);
    expect(lines.first.time, const Duration(seconds: 1));
    expect(lines.last.time, const Duration(milliseconds: 2500));
  });
  test('No consent never creates network activity', () async {
    final client = LyricsClient();
    expect(
      await client.fetch(
        consent: false,
        title: 'Synthetic',
        artist: 'Test',
        album: 'Fixture',
        seconds: 30,
      ),
      null,
    );
    client.cancel();
  });
  for (final screen in [null, ...SidebarScreen.values]) {
    for (final dark in [true, false]) {
      for (final dpr in [1.5]) {
        for (final size in [
          const Size(280, 600),
          const Size(400, 900),
          const Size(460, 1200),
        ]) {
          for (final scale in [1.0, 2.0]) {
            testWidgets(
              'Sidebar ${screen?.name ?? 'first page'} dark $dark ${size.width} dpr $dpr text $scale',
              (tester) async {
                tester.view.physicalSize = Size(
                  size.width * dpr,
                  size.height * dpr,
                );
                tester.view.devicePixelRatio = dpr;
                addTearDown(tester.view.reset);
                await tester.pumpWidget(
                  ProviderScope(
                    overrides: [
                      ...contain(),
                      shellSettingsProvider.overrideWith(Settings.new),
                      desktopNotificationsProvider.overrideWith(
                        Notifications.new,
                      ),
                      displayBrightnessProvider.overrideWith(Brightness.new),
                      displayLayoutProvider.overrideWith(Layout.new),
                      microphonesProvider.overrideWith(Microphones.new),
                      audioDevicesProvider.overrideWith(Devices.new),
                      appAudioProvider.overrideWith(Streams.new),
                      bluetoothProvider.overrideWith(Bluetooth.new),
                      sessionPowerProvider.overrideWith(Power.new),
                      denialProfileProvider.overrideWith((_) => profile()),
                    ],
                    child: ShellTheme(
                      data: ShellThemeData(
                        colors: dark
                            ? ShellColorScheme.dark
                            : ShellColorScheme.light,
                      ),
                      child: MaterialApp(
                        home: MediaQuery(
                          data: MediaQueryData(
                            size: size,
                            devicePixelRatio: dpr,
                            textScaler: TextScaler.linear(scale),
                          ),
                          child: Scaffold(
                            body: SidebarPanel(
                              services: Services(),
                              initialScreen: screen,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 300));
                expect(tester.takeException(), null);
                expect(pressable('Denial Settings'), findsOneWidget);
                expect(pressable('Sidebar preferences'), findsOneWidget);
                await tester.pumpWidget(const SizedBox());
              },
            );
          }
        }
      }
    }
  }
}
