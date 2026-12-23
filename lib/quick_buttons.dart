// SPDX-License-Identifier: GPL-3.0-only
/// The grid of buttons on the first page.
library;

import 'package:denial_flutter_sdk/services.dart' show ShellServices;
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cable.dart';
import 'controls.dart';
import 'look.dart';
import 'options.dart';

/// The radii of a button that is off, on, and pressed.
const offRadius = 28.0, onRadius = 22.0, pressedRadius = 17.0;

/// The system's name for a power profile, in words.
String profileLabel(String profile) => switch (profile) {
  PowerProfile.powerSave => 'Power saver',
  PowerProfile.balanced => 'Balanced',
  PowerProfile.performance => 'Performance',
  _ => profile,
};

IconData profileIcon(String profile) => switch (profile) {
  PowerProfile.powerSave => Icons.eco_outlined,
  PowerProfile.performance => Icons.speed,
  _ => Icons.balance,
};

/// The power profiles that this computer offers, or an empty list when it
/// does not say.
final offeredProfilesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  try {
    final read = await ref.watch(powerProfileServiceProvider).readProfiles();
    return read?.available ?? const [];
  } on Object {
    return const [];
  }
});

/// What the Wi-Fi button says and does.
({String detail, bool available, bool on, bool busy}) wifiSummary(
  NetworkConnectivityState state,
) {
  final s = state.snapshot;
  if (!s.serviceAvailable) {
    return (
      detail: state.initializing ? 'Checking…' : 'Not available',
      available: false,
      on: false,
      busy: false,
    );
  }
  final reason = !s.wifiDeviceAvailable
      ? 'No adapter'
      : !s.wirelessHardwareEnabled
      ? 'Blocked by a switch'
      : null;
  if (reason != null) {
    return (detail: reason, available: false, on: false, busy: false);
  }
  final on = s.wirelessEnabled;
  return (
    detail: state.radioChanging
        ? on
              ? 'Turning off…'
              : 'Turning on…'
        : !on
        ? 'Off'
        : s.connectedNetwork?.ssid ??
              (s.status == NetworkConnectivityStatus.connecting
                  ? 'Connecting…'
                  : 'Not connected'),
    available: true,
    on: on,
    busy: state.radioChanging,
  );
}

/// What the network button stands for.
enum NetworkFace { wifi, cable, none, unknown }

/// The network button: Wi-Fi with its switch, or what a cable does, which has
/// none. [cable] is null until it was read.
({NetworkFace face, String name, String detail}) networkButton(
  NetworkConnectivityState state,
  CableState? cable,
) {
  final s = state.snapshot;
  final adapter = s.serviceAvailable && s.wifiDeviceAvailable;
  final online = adapter && s.connectedNetwork != null;
  final wifiFirst = adapter && (cable?.wifiFirst ?? false);
  final step = cable?.step;
  if (step == CableStep.connected && !wifiFirst) {
    return (
      face: NetworkFace.cable,
      name: 'Ethernet',
      detail: online ? 'Wi-Fi also on' : step!.label,
    );
  }
  if (step == CableStep.connecting && !wifiFirst && !online) {
    return (face: NetworkFace.cable, name: 'Ethernet', detail: step!.label);
  }
  if (adapter) {
    return (
      face: NetworkFace.wifi,
      name: 'Wi-Fi',
      detail: step == CableStep.connected && online && !state.radioChanging
          ? 'Cable also on'
          : wifiSummary(state).detail,
    );
  }
  if (cable == null || (cable.available && state.initializing)) {
    return (face: NetworkFace.unknown, name: 'Network', detail: 'Checking…');
  }
  if (!cable.available || !s.serviceAvailable) {
    return (face: NetworkFace.unknown, name: 'Network', detail: 'Unavailable');
  }
  return (
    face: NetworkFace.none,
    name: 'No network',
    detail: switch (step) {
      null => 'No adapter',
      CableStep.unplugged => 'Unplugged',
      _ => step.label,
    },
  );
}

/// What the Bluetooth button says and does.
({String detail, bool available, bool on, bool busy}) bluetoothSummary(
  BluetoothState state,
) {
  if (!state.serviceAvailable || !state.available) {
    return (
      detail: state.initializing
          ? 'Checking…'
          : state.serviceAvailable
          ? 'No adapter'
          : 'Not available',
      available: false,
      on: false,
      busy: false,
    );
  }
  final connected = state.devices.where((d) => d.connected).toList();
  return (
    detail: state.powerChanging
        ? state.powered
              ? 'Turning off…'
              : 'Turning on…'
        : !state.powered
        ? 'Off'
        : switch (connected) {
            [] => 'On',
            [final one] => one.name,
            _ => '${connected.length} devices',
          },
    available: true,
    on: state.powered,
    busy: state.powerChanging,
  );
}

/// Whether Denial draws itself dark, by the rule of its shell: glass has an
/// appearance of its own, and the other modes follow the color scheme.
bool shellIsDark(ShellAppearanceSettings appearance) =>
    appearance.transparencyMode == ShellTransparencyMode.glass
    ? appearance.glass.appearance == ShellGlassAppearance.dark
    : appearance.colorSchemePreference.effectiveBrightness == Brightness.dark;

/// Turns Denial dark or light. The color scheme is set in glass too, as the
/// apps follow only that one.
void setShellDark(WidgetRef ref, bool dark) {
  final appearance = ref.read(shellSettingsProvider).appearance;
  final control = ref.read(shellSettingsProvider.notifier);
  if (appearance.transparencyMode == ShellTransparencyMode.glass) {
    control.setGlassConfiguration(
      appearance.glass.copyWith(
        appearance: dark
            ? ShellGlassAppearance.dark
            : ShellGlassAppearance.light,
      ),
    );
  }
  control.setColorSchemePreference(
    dark
        ? DesktopColorSchemePreference.preferDark
        : DesktopColorSchemePreference.preferLight,
  );
}

class QuickButtons extends ConsumerWidget {
  const QuickButtons({
    super.key,
    required this.services,
    required this.tileHeight,
    required this.rowHeight,
    required this.onOutput,
    required this.onInput,
    required this.onWifi,
    required this.onBluetooth,
    required this.onProfiles,
  });
  final ShellServices services;
  final double tileHeight;
  final double rowHeight;
  final VoidCallback onOutput, onInput, onWifi, onBluetooth, onProfiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What the buttons say, and not every change of a signal behind it.
    final wifi = ref.watch(networkConnectivityProvider.select(wifiSummary));
    final cable = ref.watch(cableProvider).value;
    final button = ref.watch(
      networkConnectivityProvider.select((s) => networkButton(s, cable)),
    );
    final bluetooth = ref.watch(bluetoothProvider.select(bluetoothSummary));
    final silent = ref.watch(
      desktopNotificationsProvider.select((s) => s.doNotDisturb),
    );
    final sound = ref.watch(services.volumeAvailable);
    final muted = ref.watch(services.muted);
    final mic = ref.watch(microphonesProvider.select((s) => s?.muted));
    final dark = ref.watch(
      shellSettingsProvider.select((s) => shellIsDark(s.appearance)),
    );
    final airplane = ref.watch(airplaneModeProvider);
    final power = ref.watch(desktopPowerModesProvider);
    final offered = ref.watch(offeredProfilesProvider).value ?? const [];
    final profile = profileLabel(power.systemProfile);

    return SidebarCard(
      child: Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: tileHeight,
            child: Row(
              spacing: 6,
              children: [
                Expanded(
                  flex: 158,
                  child: button.face != NetworkFace.wifi
                      ? StatusTile(
                          name: button.name,
                          detail: button.detail,
                          icon: switch (button.face) {
                            NetworkFace.cable => Icons.lan_outlined,
                            NetworkFace.none => Icons.link_off,
                            _ => Icons.help_outline,
                          },
                          on:
                              button.face == NetworkFace.cable &&
                              cable?.step == CableStep.connected,
                          onOpen: onWifi,
                        )
                      : WideTile(
                          name: button.name,
                          icon: wifi.on ? Icons.wifi : Icons.wifi_off,
                          summary: (
                            detail: button.detail,
                            available: wifi.available,
                            on: wifi.on,
                            busy: wifi.busy,
                          ),
                          onOpen: onWifi,
                          onToggle: () => ref
                              .read(networkConnectivityProvider.notifier)
                              .setWirelessEnabled(!wifi.on),
                        ),
                ),
                Expanded(
                  flex: 158,
                  child: WideTile(
                    name: 'Bluetooth',
                    icon: bluetooth.on || !bluetooth.available
                        ? Icons.bluetooth
                        : Icons.bluetooth_disabled,
                    summary: bluetooth,
                    onOpen: onBluetooth,
                    onToggle: () => ref
                        .read(bluetoothProvider.notifier)
                        .setPowered(!bluetooth.on),
                  ),
                ),
                Expanded(
                  flex: 76,
                  child: SmallTile(
                    name: 'Do not disturb',
                    state: silent ? 'on' : 'off',
                    icon: silent
                        ? Icons.do_not_disturb_on
                        : Icons.do_not_disturb_on_outlined,
                    on: silent,
                    onTap: ref
                        .read(desktopNotificationsProvider.notifier)
                        .toggleDoNotDisturb,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: tileHeight,
            child: Row(
              spacing: 6,
              children: [
                for (final tile in [
                  SmallTile(
                    name: 'Sound',
                    state: !sound
                        ? 'no output'
                        : muted
                        ? 'muted'
                        : 'on',
                    icon: muted || !sound ? Icons.volume_off : Icons.volume_up,
                    on: sound && !muted,
                    onTap: sound ? () => services.setMuted(!muted) : null,
                    onMenu: onOutput,
                  ),
                  SmallTile(
                    name: 'Microphone',
                    state: switch (mic) {
                      null => 'no input',
                      true => 'muted',
                      false => 'on',
                    },
                    icon: mic == false ? Icons.mic : Icons.mic_off,
                    on: mic == false,
                    onTap: mic == null
                        ? null
                        : () => ref
                              .read(microphonesProvider.notifier)
                              .setMuted(!mic),
                    onMenu: onInput,
                  ),
                  SmallTile(
                    name: 'Dark mode',
                    state: dark ? 'on' : 'off',
                    icon: Icons.dark_mode,
                    on: dark,
                    onTap: () => setShellDark(ref, !dark),
                  ),
                  SmallTile(
                    name: 'Airplane mode',
                    state: airplane.busy
                        ? airplane.enabled
                              ? 'turning off…'
                              : 'turning on…'
                        : airplane.enabled
                        ? 'on'
                        : 'off',
                    icon: Icons.flight,
                    on: airplane.enabled,
                    onTap: () {
                      if (airplane.busy) return;
                      ref.read(airplaneModeProvider.notifier).toggle();
                    },
                  ),
                  SmallTile(
                    name: 'Power profile',
                    state: power.systemAvailable ? profile : 'not available',
                    icon: profileIcon(power.systemProfile),
                    on:
                        power.systemAvailable &&
                        power.systemProfile != PowerProfile.balanced,
                    onTap: !power.systemAvailable
                        ? null
                        : () {
                            if (power.systemChanging) return;
                            ref
                                .read(desktopPowerModesProvider.notifier)
                                .selectSystemProfile(
                                  PowerProfile.next(
                                    power.systemProfile,
                                    offered,
                                  ),
                                );
                          },
                    onMenu: power.systemAvailable ? onProfiles : null,
                    chevron: true,
                  ),
                ])
                  Expanded(child: tile),
              ],
            ),
          ),
          SizedBox(
            height: rowHeight,
            child: SwitchRow(
              label: 'Hide in fullscreen',
              icon: Icons.fullscreen,
              minHeight: 36,
              oneLine: true,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              value: hideFullscreen.watch(ref),
              onChanged: (v) => hideFullscreen.save(ref, v),
            ),
          ),
        ],
      ),
    );
  }
}

/// One column: an icon, and a chevron when it has a menu.
class SmallTile extends StatelessWidget {
  const SmallTile({
    super.key,
    required this.name,
    required this.state,
    required this.icon,
    required this.on,
    required this.onTap,
    this.onMenu,
    this.chevron = false,
  });
  final String name;
  final String state;
  final IconData icon;
  final bool on;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;

  /// Keeps the chevron when the menu is unavailable too.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final foreground = on ? look.onAccent : look.colors.onSurface;
    final button = Pressable(
      label: '$name, $state',
      tooltip: '$name, $state',
      toggled: on,
      onTap: onTap,
      onMenu: onMenu,
      radius: on ? onRadius : offRadius,
      pressedRadius: pressedRadius,
      color: on ? look.accent : look.block,
      foreground: foreground,
      child: Center(
        child: Padding(
          padding: EdgeInsets.only(right: onMenu != null || chevron ? 20 : 0),
          child: Icon(icon, size: 24),
        ),
      ),
    );
    if (onMenu == null && !chevron) return button;
    return Stack(
      fit: StackFit.expand,
      children: [
        button,
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: 28,
          // The Menu key opens the same screen from the button itself.
          child: ExcludeFocus(
            child: Pressable(
              label: '$name options',
              tooltip: '$name options',
              onTap: onMenu,
              radius: 14,
              foreground: foreground,
              child: const Center(child: Icon(Icons.chevron_right, size: 18)),
            ),
          ),
        ),
      ],
    );
  }
}

/// The name and the state of a button that is two columns wide.
class _TileText extends StatelessWidget {
  const _TileText(this.name, this.detail);
  final String name, detail;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 13,
          height: 1.3,
          fontWeight: FontWeight.w500,
        ),
      ),
      Text(
        detail,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, height: 1.3, color: quietColor(context)),
      ),
    ],
  );
}

/// Two columns that only say something. All of it opens a screen, and the
/// icon has no disc, because a disc is a switch on the other buttons.
class StatusTile extends StatelessWidget {
  const StatusTile({
    super.key,
    required this.name,
    required this.detail,
    required this.icon,
    required this.on,
    required this.onOpen,
  });
  final String name, detail;
  final IconData icon;

  /// Colors the icon.
  final bool on;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 130;
        return Pressable(
          label: '$name, $detail',
          tooltip: '$name, $detail',
          onTap: onOpen,
          onMenu: onOpen,
          radius: offRadius,
          pressedRadius: pressedRadius,
          color: look.block,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, wide ? 6 : 8, 0),
            child: Row(
              children: [
                Icon(icon, size: 24, color: on ? look.accent : null),
                const SizedBox(width: 16),
                Expanded(child: _TileText(name, detail)),
                if (wide) const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Two columns: the icon is a switch, the rest opens a screen.
class WideTile extends StatelessWidget {
  const WideTile({
    super.key,
    required this.name,
    required this.icon,
    required this.summary,
    required this.onOpen,
    required this.onToggle,
  });
  final String name;
  final IconData icon;
  final ({String detail, bool available, bool on, bool busy}) summary;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final (:detail, :available, :on, :busy) = summary;
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 130;
        return Stack(
          fit: StackFit.expand,
          children: [
            Pressable(
              label: '$name, $detail',
              tooltip: '$name, $detail',
              onTap: available ? onOpen : null,
              onMenu: available ? onOpen : null,
              radius: on ? onRadius : offRadius,
              pressedRadius: pressedRadius,
              color: look.block,
              child: Padding(
                padding: EdgeInsets.fromLTRB(56, 0, wide ? 6 : 8, 0),
                child: Row(
                  children: [
                    Expanded(child: _TileText(name, detail)),
                    if (wide) const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 8,
              top: 0,
              bottom: 0,
              child: Center(
                child: SizedBox.square(
                  dimension: 40,
                  child: Pressable(
                    label: 'Turn $name ${on ? 'off' : 'on'}',
                    tooltip: available
                        ? 'Turn $name ${on ? 'off' : 'on'}'
                        : detail,
                    toggled: on,
                    onTap: !available
                        ? null
                        : busy
                        ? () {}
                        : onToggle,
                    radius: on ? 14 : 20,
                    pressedRadius: 12,
                    color: on ? look.accent : look.item,
                    foreground: on ? look.onAccent : look.colors.onSurface,
                    child: Center(child: Icon(icon, size: 24)),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
