// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/cable.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/dashboard_hover.dart';
import 'package:licorice_nook_bar/denial_profile.dart';
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/lyrics.dart';
import 'package:licorice_nook_bar/lyrics_view.dart';
import 'package:licorice_nook_bar/media_section.dart';
import 'package:licorice_nook_bar/power.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/materials.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:licorice_nook_bar/tasks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'sidebar_test.dart' as base;
import 'lyrics_transport_test.dart' as http;

class MutableSettings extends ShellSettingsController {
  @override
  ShellSettings build() => const ShellSettings();
  @override
  void setPluginOption(String id, Object value) {
    state = state.copyWith(
      plugins: ShellPluginSettings(
        values: {...state.plugins.values, id: value},
      ),
    );
  }

  @override
  void setOverlayPlacement(
    ShellOverlaySurface surface,
    ShellPopupPlacement placement,
  ) => state = state.copyWith(
    overlays: state.overlays.withPlacement(surface, placement),
  );
}

class Ready extends ShellSettingsSyncStatusController {
  @override
  ShellSettingsSyncStatus build() => const ShellSettingsSyncStatus.ready();
}

/// Records every request. Nothing reaches a compositor.
class Shortcuts extends ShortcutConfigurationController {
  Set<String> taken = {};
  final added = <DenialShortcutBinding>[];
  bool accept = true;
  int validated = 0;
  @override
  ShortcutConfigurationState build() => configure([]);
  ShortcutConfigurationState configure(List<DenialShortcutBinding> bindings) =>
      ShortcutConfigurationState(
        loading: false,
        configuration: DenialShortcutConfiguration(
          revision: 1,
          shortcuts: bindings,
          supportedActions: const [],
          supportedInputs: const [],
          pluginActions: const [
            PluginActionDescriptor(
              id: 'licorice_nook_bar.toggle',
              label: 'Toggle sidebar',
              description: '',
              provider: 'Nook Bar for Denial',
            ),
          ],
        ),
      );
  @override
  Future<DenialShortcutValidation> validateShortcut({
    required DenialShortcutBinding shortcut,
    String? existingShortcut,
  }) async {
    validated++;
    return DenialShortcutValidation(
      revision: 1,
      kind: taken.contains(shortcut.shortcut)
          ? DenialShortcutValidationKind.conflict
          : DenialShortcutValidationKind.valid,
    );
  }

  @override
  Future<bool> addShortcut(DenialShortcutBinding shortcut) async {
    added.add(shortcut);
    if (accept) state = configure([shortcut]);
    return accept;
  }
}

MprisPlaybackState track({
  String title = 'Synthetic test track',
  String artist = 'Test artist',
  int seconds = 100,
}) => MprisPlaybackState(
  serviceName: 'org.mpris.MediaPlayer2.spotify',
  identity: 'Synthetic player',
  title: title,
  artists: [artist],
  album: 'Test album',
  artUrl: '',
  length: Duration(seconds: seconds),
  position: const Duration(seconds: 2),
  observedAt: DateTime.fromMillisecondsSinceEpoch(0),
  status: MprisPlaybackStatus.paused,
  canGoNext: true,
  canGoPrevious: true,
  canPlay: true,
  canPause: true,
  canSeek: seconds > 0,
  trackId: 'constant-id',
);

class Media extends Notifier<MprisPlaybackState> {
  @override
  MprisPlaybackState build() => track();
  void update(MprisPlaybackState value) => state = value;
}

final media = NotifierProvider<Media, MprisPlaybackState>(Media.new);
final mediaValue = Provider<AsyncValue<MprisPlaybackState>>(
  (ref) => AsyncData(ref.watch(media)),
);
final players = Provider<AsyncValue<List<MprisPlaybackState>>>(
  (ref) => AsyncData([ref.watch(media)]),
);

class Commands extends base.Commands {
  @override
  Future<void> seek(Duration position) async =>
      throw StateError('Synthetic seek refusal');
  @override
  Future<void> choosePlayer(String? serviceName) async {}
}

final commands = Provider<MediaCommands>((_) => Commands());
final catalog = Provider<List<LaunchableApplication>>(
  (_) => [
    const LaunchableApplication(
      // As the shell lists it: ids are desktop entry names.
      id: 'desktop:org.denialwm.Settings.desktop',
      appId: 'org.denialwm.Settings.desktop',
      name: 'Settings',
      windowAppIds: ['org.denialwm.Settings'],
    ),
  ],
);

class Services extends base.Services {
  Completer<bool>? launch;
  final launched = <String>[];
  @override
  get media => mediaValue;
  @override
  get mediaPlayers => players;
  @override
  get mediaCommands => commands;
  @override
  get applications => catalog;
  @override
  Future<bool> launchApplication(String id, {int? monitorId}) {
    launched.add(id);
    return launch?.future ?? Future.value(true);
  }

  @override
  Widget buildApplicationIcon(BuildContext c, String appId) =>
      const Icon(Icons.apps);
}

class Windows extends Notifier<List<DenialWindow>> {
  @override
  List<DenialWindow> build() => [];
  void update(List<DenialWindow> value) => state = value;
}

final windows = NotifierProvider<Windows, List<DenialWindow>>(Windows.new);
DenialWindow window({
  bool fullscreen = false,
  bool maximized = false,
  int monitor = 2,
  int workspace = 9,
}) => DenialWindow(
  objectId: 1,
  objectKind: 'xdg',
  surfaceId: 1,
  windowId: 1,
  textureId: 1,
  title: 'Synthetic app',
  appId: 'test.app',
  width: 400,
  height: 900,
  surfaceX: 0,
  surfaceY: 0,
  surfaceWidth: 400,
  surfaceHeight: 900,
  textureSourceX: 0,
  textureSourceY: 0,
  textureSourceWidth: 400,
  textureSourceHeight: 900,
  geometryX: 0,
  geometryY: 0,
  geometryWidth: 400,
  geometryHeight: 900,
  monitorId: monitor,
  workspaceId: workspace,
  transform: 0,
  scale120: 120,
  fullscreen: fullscreen,
  maximized: maximized,
);
DisplayLayout layout(List<int> monitors) => DisplayLayout(
  epoch: 0,
  globalOrigin: Offset.zero,
  logicalSize: const Size(800, 900),
  pixelSize: const Size(800, 900),
  engineScale: 1,
  tickerMonitorId: 1,
  systemBarMonitorId: 1,
  systemBarSide: PanelEdge.bottom,
  systemBarThickness: 0,
  outputs: [
    for (final id in monitors)
      DisplayOutput(
        monitorId: id,
        name: 'out$id',
        logicalRect: Rect.fromLTWH((id - 1) * 400.0, 0, 400, 900),
        pixelSize: const Size(400, 900),
        scale: 1,
        refreshRate: 60,
      ),
  ],
);

class Layout extends DisplayLayoutController {
  @override
  DisplayLayout? build() => layout([1, 2]);
  void update(List<int> monitors) => state = layout(monitors);
}

class FixedLayout extends DisplayLayoutController {
  FixedLayout(this.value);
  final DisplayLayout value;
  @override
  DisplayLayout? build() => value;
}

class Power extends SessionPowerController {
  int confirmed = 0, cancelled = 0;
  @override
  SessionPowerState build() => SessionPowerState.initial().copyWith(
    initialized: true,
    snapshot: LogindSnapshot(
      serviceAvailable: true,
      capabilities: {
        for (final a in LogindAction.values) a: LogindCapability.available,
      },
      inhibitors: [],
    ),
  );
  @override
  Future<void> request(SessionPowerAction action) async {
    if (!state.busy && state.confirmationAction == null) {
      state = state.copyWith(confirmationAction: action);
    }
  }

  @override
  Future<void> confirm() async {
    confirmed++;
    state = state.copyWith(busyAction: state.confirmationAction);
  }

  @override
  void cancelConfirmation() {
    if (!state.busy && state.confirmationAction != null) cancelled++;
    super.cancelConfirmation();
  }

  void pending(SessionPowerAction action) =>
      state = state.copyWith(confirmationAction: action);
}

ProviderContainer container({
  bool populated = false,
  Stream<DenialProfile>? profile,
  Stream<CableState>? cable,
  DateTime Function() clock = DateTime.now,
  DisplayLayout? displays,
  DisplayLayoutController? screens,
  RuntimePaths? paths,
  Future<Duration?> Function()? uptime,
  NetworkSnapshot? network,
  CaptureWorld? capture,
  List<DesktopNotification>? messages,
  BluetoothState? bluetooth,
  List<Override> overrides = const [],
}) => ProviderContainer(
  overrides: [
    ...base.contain(
      paths: paths,
      uptime: uptime,
      network: network,
      cable: cable,
      capture: capture,
    ),
    mediaClockProvider.overrideWithValue(clock),
    wallClockProvider.overrideWithValue(clock),
    shellSettingsProvider.overrideWith(MutableSettings.new),
    shellSettingsSyncStatusProvider.overrideWith(Ready.new),
    shortcutConfigurationProvider.overrideWith(Shortcuts.new),
    desktopNotificationsProvider.overrideWith(
      messages != null
          ? () => FakeNotifications(messages)
          : populated
          ? PopulatedNotifications.new
          : base.Notifications.new,
    ),
    displayBrightnessProvider.overrideWith(base.Brightness.new),
    displayLayoutProvider.overrideWith(
      screens != null
          ? () => screens
          : displays == null
          ? Layout.new
          : () => FixedLayout(displays),
    ),
    microphonesProvider.overrideWith(base.Microphones.new),
    audioDevicesProvider.overrideWith(
      populated ? PopulatedDevices.new : base.Devices.new,
    ),
    appAudioProvider.overrideWith(
      populated ? PopulatedStreams.new : base.Streams.new,
    ),
    bluetoothProvider.overrideWith(
      bluetooth != null
          ? () => FakeBluetooth(bluetooth)
          : populated
          ? PopulatedBluetooth.new
          : base.Bluetooth.new,
    ),
    sessionPowerProvider.overrideWith(Power.new),
    denialProfileProvider.overrideWith((_) => profile ?? base.profile()),
    userAppWindowsProvider.overrideWith((ref) => ref.watch(windows)),
    ...overrides,
  ],
);
Widget app(
  ProviderContainer c,
  Widget child, {
  bool dark = true,
  Size size = const Size(400, 900),
  double dpr = 1,
  double textScale = 1,
  bool reduced = false,
  ShellTransparencyMode mode = ShellTransparencyMode.blur,
}) => UncontrolledProviderScope(
  container: c,
  child: ShellTheme(
    data: ShellThemeData(
      colors: dark ? ShellColorScheme.dark : ShellColorScheme.light,
      panelOpacity: const ShellAppearanceSettings().panelOpacity,
      transparencyMode: mode,
    ),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Builder(
        builder: (context) => Theme(
          data: sidebarTheme(context.applicationTheme.materialTheme, dpr),
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              devicePixelRatio: dpr,
              textScaler: TextScaler.linear(textScale),
              disableAnimations: reduced,
            ),
            child: child,
          ),
        ),
      ),
    ),
  ),
);
Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
  await t.pump();
}

ShellSurfaceEnvironment environment(int id, {bool locked = false}) =>
    ShellSurfaceEnvironment(
      output: layout([id]).outputs.single,
      workArea: Rect.fromLTWH((id - 1) * 400.0, 0, 400, 900),
      isMainOutput: id == 1,
      workspaceId: 1,
      fullscreen: false,
      overview: false,
      desktopVisible: false,
      wallpaperSelectorVisible: false,
      locked: locked,
      settings: const ShellSettings(),
      defaultOutputSelected: true,
    );

/// One monitor of [size], in logical pixels, with an optional bar on top.
DisplayLayout screenLayout(Size size, {double scale = 1, double bar = 0}) =>
    DisplayLayout(
      epoch: 0,
      globalOrigin: Offset.zero,
      logicalSize: size,
      pixelSize: size * scale,
      engineScale: scale,
      tickerMonitorId: 1,
      systemBarMonitorId: 1,
      systemBarSide: PanelEdge.top,
      systemBarThickness: bar,
      outputs: [
        DisplayOutput(
          monitorId: 1,
          name: 'out1',
          logicalRect: Offset.zero & size,
          pixelSize: size * scale,
          scale: scale,
          refreshRate: 60,
        ),
      ],
    );

ShellSurfaceEnvironment screenEnvironment(
  DisplayLayout layout, {
  bool locked = false,
}) => ShellSurfaceEnvironment(
  output: layout.outputs.single,
  workArea: layout.workAreaOf(layout.outputs.single),
  isMainOutput: true,
  workspaceId: 1,
  fullscreen: false,
  overview: false,
  desktopVisible: false,
  wallpaperSelectorVisible: false,
  locked: locked,
  settings: const ShellSettings(),
  defaultOutputSelected: true,
);

void main() {
  setUpAll(base.loadReviewFonts);
  populatedTests();
  tearDown(() => sidebar.close());
  testWidgets(
    'Actual view removes all input for global fullscreen and lock and restores state',
    (t) async {
      final c = container();
      addTearDown(c.dispose);
      final events = StreamController<ShellSurfaceEnvironment>.broadcast(
        sync: true,
      );
      addTearDown(events.close);
      t.view.physicalSize = const Size(800, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        app(
          c,
          Stack(
            children: [
              for (final id in [1, 2])
                Positioned(
                  left: (id - 1) * 400.0,
                  top: 0,
                  width: 400,
                  height: 900,
                  child: SidebarView(
                    surface: ShellSurfaceContext(
                      environment: environment(id),
                      events: id == 1 ? events.stream : const Stream.empty(),
                      services: Services(),
                    ),
                  ),
                ),
            ],
          ),
          size: const Size(800, 900),
        ),
      );
      ShellInteractionSnapshot registry() =>
          c.read(shellInteractionRegistryProvider);
      expect(registry().childRegionsAboveWindows, isEmpty);
      expect(registry().capturesKeyboard, false);
      sidebar.open(1);
      await settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget);
      expect(registry().childRegionsAboveWindows, isNotEmpty);
      expect(registry().capturesKeyboard, true);
      c.read(windows.notifier).update([window(fullscreen: true)]);
      await settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget); // switch off
      c
          .read(shellSettingsProvider.notifier)
          .setPluginOption(hideFullscreen.id, true);
      await settle(t);
      expect(find.byType(SidebarPanel), findsNothing);
      expect(registry().childRegionsAboveWindows, isEmpty);
      expect(registry().capturesKeyboard, false);
      expect(sidebar.opened, true);
      c.read(windows.notifier).update([window(maximized: true)]);
      await settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget);
      expect(registry().capturesKeyboard, true);
      events.add(environment(1, locked: true));
      await settle(t);
      expect(find.byType(SidebarPanel), findsNothing);
      expect(registry().childRegionsAboveWindows, isEmpty);
      expect(registry().capturesKeyboard, false);
      events.add(environment(1));
      await settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget);
      sidebar.close();
      c.read(windows.notifier).update([window(fullscreen: true)]);
      await settle(t);
      c.read(windows.notifier).update([]);
      await settle(t);
      expect(find.byType(SidebarPanel), findsNothing);
      expect(registry().capturesKeyboard, false);
    },
  );
  testWidgets(
    'Invalid and disconnected target fall back to primary, without duplicate input',
    (t) async {
      final c = container();
      addTearDown(c.dispose);
      t.view.physicalSize = const Size(800, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        app(
          c,
          Stack(
            children: [
              for (final id in [1, 2])
                Positioned(
                  left: (id - 1) * 400.0,
                  top: 0,
                  width: 400,
                  height: 900,
                  child: SidebarView(
                    surface: ShellSurfaceContext(
                      environment: environment(id),
                      events: const Stream.empty(),
                      services: Services(),
                    ),
                  ),
                ),
            ],
          ),
          size: const Size(800, 900),
        ),
      );
      sidebar.open(999);
      await settle(t);
      expect(t.getTopLeft(find.byType(SidebarPanel)).dx, lessThan(400));
      sidebar.open(2);
      await settle(t);
      expect(t.getTopLeft(find.byType(SidebarPanel)).dx, greaterThan(400));
      (c.read(displayLayoutProvider.notifier) as Layout).update([1]);
      await settle(t);
      expect(find.byType(SidebarPanel), findsOneWidget);
      expect(t.getTopLeft(find.byType(SidebarPanel)).dx, lessThan(400));
      ShellInteractionSnapshot registry() =>
          c.read(shellInteractionRegistryProvider);
      expect(
        registry().childRegionsAboveWindows.every((r) => r.right <= 400),
        true,
      );
    },
  );
  testWidgets(
    'Late duration and artist updates refetch; rapid tracks and revocation cannot show stale lyrics',
    (t) async {
      t.view.physicalSize = const Size(520, 960);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = container();
      addTearDown(c.dispose);
      final replies = <Completer<LyricsResponse>>[];
      final transports = <http.FakeTransport>[];
      final client = LyricsClient(
        transport: () {
          final gate = Completer<LyricsResponse>();
          replies.add(gate);
          final transport = http.FakeTransport((_) => gate.future);
          transports.add(transport);
          return transport;
        },
      );
      c.read(media.notifier).update(track(seconds: 0));
      c
          .read(shellSettingsProvider.notifier)
          .setPluginOption(onlineLyrics.id, true);
      await t.pumpWidget(
        app(c, SidebarPanel(services: Services(), lyricsClient: client)),
      );
      await settle(t);
      expect(transports, isEmpty);
      c.read(media.notifier).update(track());
      await settle(t);
      expect(transports.length, 1);
      c.read(media.notifier).update(track(artist: 'Updated artist'));
      await settle(t);
      expect(transports.length, 2);
      expect(transports.first.closed, true);
      replies.first.complete(http.reply(200, text: 'Stale duration'));
      replies[1].complete(http.reply(200, text: 'Current artist'));
      await settle(t);
      expect(find.textContaining('Stale duration'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is LyricsViewport &&
              w.lines.any((l) => l.text == 'Current artist'),
        ),
        findsOneWidget,
      );
      c.read(media.notifier).update(track(title: 'Rapid A'));
      await settle(t);
      c.read(media.notifier).update(track(title: 'Rapid B'));
      await settle(t);
      expect(transports.length, 4);
      replies[2].complete(http.reply(200, text: 'Stale rapid'));
      replies[3].complete(http.reply(200, text: 'Current rapid'));
      await settle(t);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is LyricsViewport &&
              w.lines.any((l) => l.text == 'Stale rapid'),
        ),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is LyricsViewport &&
              w.lines.any((l) => l.text == 'Current rapid'),
        ),
        findsOneWidget,
      );
      c.read(media.notifier).update(track(title: 'Pending revocation'));
      await settle(t);
      c
          .read(shellSettingsProvider.notifier)
          .setPluginOption(onlineLyrics.id, false);
      await settle(t);
      expect(transports.last.closed, true);
      replies.last.complete(http.reply(200, text: 'Revoked'));
      await settle(t);
      expect(
        find.byWidgetPredicate(
          (w) => w is LyricsViewport && w.lines.any((l) => l.text == 'Revoked'),
        ),
        findsNothing,
      );
      expect(find.text('Turn on'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Seek error is caught and Settings completion after dispose is harmless',
    (t) async {
      final c = container();
      addTearDown(c.dispose);
      final services = Services()..launch = Completer<bool>();
      await t.pumpWidget(app(c, SidebarPanel(services: services)));
      await settle(t);
      final bar = find.descendant(
        of: find.byType(PositionBar),
        matching: find.byWidgetPredicate(
          (w) => w is GestureDetector && w.onHorizontalDragUpdate != null,
        ),
      );
      await t.drag(bar, const Offset(35, 0));
      await settle(t);
      expect(find.text('The player did not respond.'), findsOneWidget);
      await t.pumpWidget(app(c, SidebarPanel(services: services)));
      await settle(t);
      await t.tap(base.pressable('Denial Settings'));
      expect(services.launched, ['desktop:org.denialwm.Settings.desktop']);
      await t.pumpWidget(const SizedBox());
      services.launch!.complete(false);
      await settle(t);
      expect(t.takeException(), null);
    },
  );
  testWidgets(
    'Power has human labels, busy guard and releases only owned confirmations',
    (t) async {
      final c = container();
      addTearDown(c.dispose);
      await t.pumpWidget(app(c, PowerScreen(onDone: () {})));
      await settle(t);
      await t.tap(find.text('Shut down'));
      await settle(t);
      expect(find.text('Shut down?'), findsOneWidget);
      expect(find.textContaining('powerOff'), findsNothing);
      final controller = c.read(sessionPowerProvider.notifier) as Power;
      await t.tap(find.text('Shut down'));
      await settle(t);
      expect(controller.confirmed, 1);
      await t.tap(find.text('Shut down'));
      await t.tap(find.text('Cancel'));
      await settle(t);
      expect(controller.confirmed, 1, reason: 'busy');
      await t.pumpWidget(const SizedBox());
      await settle(t);
      expect(
        controller.cancelled,
        0,
      ); // already executing, never undo session actions
    },
  );
  testWidgets(
    'Power pending confirmation is cancelled on page exit and close, not resurrected',
    (t) async {
      final c = container();
      addTearDown(c.dispose);
      await t.pumpWidget(
        app(
          c,
          SidebarPanel(
            services: Services(),
            initialScreen: SidebarScreen.power,
          ),
        ),
      );
      await settle(t);
      await t.tap(find.text('Shut down'));
      await settle(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(find.byType(PowerScreen), findsNothing);
      expect(c.read(sessionPowerProvider).confirmationAction, null);
      await t.tap(base.pressable('Power'));
      await settle(t);
      expect(find.text('Shut down?'), findsNothing);
      await t.tap(find.text('Log out'));
      await settle(t);
      await t.pumpWidget(const SizedBox());
      await settle(t);
      expect(c.read(sessionPowerProvider).confirmationAction, null);
      final controller = c.read(sessionPowerProvider.notifier) as Power;
      controller.pending(SessionPowerAction.reboot);
      await t.pumpWidget(app(c, PowerScreen(onDone: () {})));
      await settle(t);
      await t.pumpWidget(const SizedBox());
      await settle(t);
      expect(
        c.read(sessionPowerProvider).confirmationAction,
        SessionPowerAction.reboot,
      );
    },
  );
}

DesktopNotification notification(int id, {bool clearable = true}) =>
    DesktopNotification(
      id: id,
      sender: 'synthetic.sender',
      appName: 'Test files',
      appIcon: '',
      summary: 'Synthetic transfer $id',
      body: 'Synthetic notification body for layout review.',
      actions: [
        const DesktopNotificationAction(key: 'open', label: 'Open file'),
      ],
      urgency: DesktopNotificationUrgency.normal,
      category: 'transfer',
      desktopEntry: 'test.files',
      imagePath: '',
      imageData: null,
      resident: false,
      transient: false,
      suppressSound: true,
      actionIcons: false,
      soundName: '',
      soundFile: '',
      x: 0,
      y: 0,
      hasPosition: false,
      progress: 0,
      hasProgress: false,
      expireTimeoutMs: 0,
      clearable: clearable,
    );

class PopulatedNotifications extends DesktopNotificationsController {
  @override
  DesktopNotificationsState build() => DesktopNotificationsState(
    history: [
      for (final id in [1, 2])
        DesktopNotificationRecord(
          notification: notification(id, clearable: id == 1),
          sequence: id,
          unread: true,
        ),
    ],
    active: {
      for (final id in [1, 2]) id: notification(id, clearable: id == 1),
    },
    doNotDisturb: true,
  );
  @override
  bool invokeAction(int id, String action) => false;
  @override
  bool dismissFromHistory(int id) => false;
  @override
  void toggleDoNotDisturb() =>
      state = state.copyWith(doNotDisturb: !state.doNotDisturb);
}

class PopulatedDevices extends base.Devices {
  @override
  AudioDevicesState build() => const AudioDevicesState(
    devices: [
      AudioOutputDevice(
        name: 'speakers',
        description: 'Test speakers',
        active: true,
        available: true,
      ),
      AudioOutputDevice(
        name: 'headphones',
        description: 'Test headphones',
        active: false,
        available: true,
      ),
    ],
    loading: false,
    changing: false,
    error: null,
  );
}

class PopulatedStreams extends base.Streams {
  @override
  AppAudioState build() => const AppAudioState(
    streams: [
      AppAudioStream(
        id: 11,
        name: 'Test browser',
        level: 0.54,
        muted: false,
        appId: 'test.browser',
      ),
      AppAudioStream(
        id: 12,
        name: 'Test player',
        level: 0.82,
        muted: true,
        appId: 'test.player',
      ),
    ],
    loading: false,
    error: null,
  );
}

class PopulatedBluetooth extends base.Bluetooth {
  @override
  BluetoothState build() => BluetoothState(
    serviceAvailable: true,
    available: true,
    adapterName: 'Test adapter',
    powered: true,
    discovering: false,
    pairable: true,
    devices: [
      const BluetoothDeviceInfo(
        objectPath: '/synthetic/one',
        adapterPath: '/synthetic',
        address: '00:00:00:00:00:01',
        name: 'Test headphones',
        icon: '',
        connected: true,
        paired: true,
        trusted: true,
        blocked: false,
        servicesResolved: true,
        signalStrength: null,
      ),
    ],
    initializing: false,
    refreshing: false,
    scanning: false,
    powerChanging: false,
    busyDevices: {},
    pairingRequest: const BluetoothPairingRequest(
      id: 1,
      kind: BluetoothPairingRequestKind.pinCode,
      devicePath: '/synthetic/two',
      address: '00:00:00:00:00:02',
      deviceName: 'Test keyboard',
    ),
  );
  @override
  void respondToPairing({required bool accepted, String? response}) {}
}

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05));
}

void populatedTests() {
  for (final dark in [true, false]) {
    for (final dpr in [1.5]) {
      for (final scenario in [
        'panel',
        'notification-actions',
        'notification-collapsed',
        'sliders-middle',
        'audio',
        'bluetooth-pin',
        'power-confirm',
        'power-busy',
        'lyrics-sync',
        'lyrics-offline',
        'lyrics-instrumental',
        'lyrics-unsynced',
        'prefs-off',
        'prefs-restore',
        'narrow-focus',
        'end-scroll',
      ]) {
        testWidgets('Review $scenario dark $dark dpr $dpr', (t) async {
          final narrow = scenario == 'narrow-focus';
          final size = narrow ? const Size(280, 600) : const Size(400, 900);
          final textScale = (narrow || scenario == 'end-scroll') ? 2.0 : 1.0;
          t.view.physicalSize = Size(size.width * dpr, size.height * dpr);
          t.view.devicePixelRatio = dpr;
          addTearDown(t.view.reset);
          final c = container(populated: true);
          addTearDown(c.dispose);
          final services = Services();
          final isLyrics = scenario.startsWith('lyrics-');
          final lyrics = LyricsClient(
            transport: () => http.FakeTransport((_) async {
              if (scenario == 'lyrics-offline') {
                throw const SocketException('Synthetic offline');
              }
              if (scenario == 'lyrics-unsynced') {
                return LyricsResponse(
                  200,
                  Stream.value(
                    utf8.encode(
                      '{"plainLyrics":"Synthetic unsynchronized fixture","instrumental":false}',
                    ),
                  ),
                );
              }
              if (scenario == 'lyrics-sync') {
                return LyricsResponse(
                  200,
                  Stream.value(
                    utf8.encode(
                      jsonEncode({
                        'syncedLyrics': '[00:00.00]Synthetic opening line\n[00:01.00]Synthetic current line\n[02:00.00]Synthetic following line',
                        'instrumental': false,
                      }),
                    ),
                  ),
                );
              }
              return http.reply(
                200,
                text: 'Synthetic lyric fixture',
                instrumental: scenario == 'lyrics-instrumental',
              );
            }),
          );
          if (isLyrics) {
            c
                .read(shellSettingsProvider.notifier)
                .setPluginOption(onlineLyrics.id, true);
          }
          if (scenario == 'prefs-restore') {
            turnOffDashboardHover(
              c.read(shellSettingsProvider),
              c.read(shellSettingsProvider.notifier),
            );
          }
          final screen = switch (scenario) {
            'power-confirm' || 'power-busy' => SidebarScreen.power,
            'prefs-off' ||
            'prefs-restore' ||
            'narrow-focus' ||
            'end-scroll' => SidebarScreen.preferences,
            'audio' => SidebarScreen.output,
            'bluetooth-pin' => SidebarScreen.bluetooth,
            _ => null,
          };
          await t.pumpWidget(
            app(
              c,
              Center(
                child: SidebarPanel(
                  services: services,
                  initialScreen: screen,
                  lyricsClient: lyrics,
                ),
              ),
              dark: dark,
              size: size,
              dpr: dpr,
              textScale: textScale,
            ),
          );
          await settle(t);
          if (scenario == 'power-confirm' || scenario == 'power-busy') {
            await t.tap(find.text('Shut down'));
            await settle(t);
            if (scenario == 'power-busy') {
              await t.tap(find.text('Shut down'));
              await settle(t);
            }
          }
          if (scenario == 'notification-actions') {
            await t.ensureVisible(find.text('Synthetic transfer 1'));
            await t.tap(find.text('Synthetic transfer 1'));
            await settle(t);
            await t.ensureVisible(find.text('Open file').first);
            await settle(t);
          }
          if (scenario == 'audio') {
            await t.ensureVisible(find.text('Test browser').first);
            await settle(t);
          }
          if (scenario == 'narrow-focus' || scenario == 'end-scroll') {
            await t.drag(
              find.text('Online lyrics (Spotify only)'),
              Offset.zero,
              warnIfMissed: false,
            );
            await t.ensureVisible(find.text('Online lyrics (Spotify only)'));
            await settle(t);
            expect(find.text('Done').hitTestable(), findsOneWidget);
          }
          if (scenario == 'sliders-middle') {
            final sliders = t.widgetList<LevelSlider>(find.byType(LevelSlider));
            expect(sliders.length, 3);
            for (final slider in sliders) {
              expect(slider.value, greaterThan(0));
              expect(slider.value, lessThan(slider.max));
            }
            await settle(t);
          }
          // Validate semantic pairs from the same inherited Theme that paints controls.
          final theme = Theme.of(t.element(find.byType(SidebarCard).first));
          final colors = theme.colorScheme;
          expect(
            contrast(colors.primary, colors.onPrimary),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrast(colors.primaryContainer, colors.onPrimaryContainer),
            greaterThanOrEqualTo(3),
          );
          // Read actual inherited component themes used by both seek and controls.
          for (final slider in find.byType(Slider).evaluate()) {
            final resolved = SliderTheme.of(slider);
            expect(
              contrast(resolved.thumbColor!, resolved.activeTrackColor!),
              greaterThanOrEqualTo(3),
            );
            expect(
              contrast(resolved.thumbColor!, resolved.inactiveTrackColor!),
              greaterThanOrEqualTo(3),
            );
          }
          expect(t.takeException(), null);
          await t.pumpWidget(const SizedBox());
          await settle(t);
        });
      }
    }
  }
  testWidgets(
    'Escape closes the screen and then the panel, and the input is released',
    (t) async {
      const size = Size(280, 600);
      final displays = screenLayout(size);
      final c = container(populated: true, displays: displays);
      addTearDown(c.dispose);
      t.view.physicalSize = const Size(280, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      sidebar.open(1);
      await t.pumpWidget(
        app(
          c,
          SidebarView(
            surface: ShellSurfaceContext(
              environment: screenEnvironment(displays),
              events: const Stream.empty(),
              services: Services(),
            ),
          ),
          size: size,
          textScale: 2,
        ),
      );
      await settle(t);
      await t.ensureVisible(base.pressable('Sidebar preferences'));
      await t.tap(base.pressable('Sidebar preferences'));
      await settle(t);
      expect(find.text('Done').hitTestable(), findsOneWidget);
      expect(base.pressable('Denial Settings').hitTestable(), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(base.pressable('Denial Settings').hitTestable(), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(sidebar.opened, false);
      expect(find.byType(SidebarPanel), findsNothing);
      expect(c.read(shellInteractionRegistryProvider).capturesKeyboard, false);
      expect(
        c.read(shellInteractionRegistryProvider).childRegionsAboveWindows,
        isEmpty,
      );
    },
  );
}
