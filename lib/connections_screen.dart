// SPDX-License-Identifier: GPL-3.0-only
/// Connections: the cable, Wi-Fi networks and Bluetooth devices.
library;

import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cable.dart';
import 'controls.dart';
import 'look.dart';
import 'quick_buttons.dart';

/// Whether a failure to connect was about the password, going by its text.
bool aboutPassword(String error) {
  final text = error.toLowerCase();
  return text.contains('password') ||
      text.contains('secret') ||
      text.contains('passphrase') ||
      text.contains('psk');
}

IconData signalIcon(int strength) => switch (strength) {
  >= 75 => Icons.signal_wifi_4_bar,
  >= 50 => Icons.network_wifi_3_bar,
  >= 25 => Icons.network_wifi_2_bar,
  _ => Icons.network_wifi_1_bar,
};

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({
    super.key,
    required this.bluetooth,
    required this.onDone,
  });

  /// Starts on Bluetooth.
  final bool bluetooth;
  final VoidCallback onDone;
  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  late bool bluetooth = widget.bluetooth;

  /// The network or device whose buttons are open.
  String? open;
  bool shown = false;
  final password = TextEditingController();
  final pin = TextEditingController();

  @override
  void dispose() {
    password.dispose();
    pin.dispose();
    super.dispose();
  }

  void toggle(String id) => setState(() {
    open = open == id ? null : id;
    shown = false;
    password.clear();
    ref.read(networkConnectivityProvider.notifier).clearError();
  });

  Future<void> join(WifiNetwork network, {String? secret}) async {
    final control = ref.read(networkConnectivityProvider.notifier);
    control.clearError();
    await control.connect(network, password: secret);
    if (!mounted) return;
    if (ref.read(networkConnectivityProvider).error == null) {
      password.clear();
      setState(() => open = null);
    }
  }

  void pressed(WifiNetwork network) {
    if (network.connected ||
        network.saved ||
        network.security.requiresPassword) {
      toggle(network.identity);
    } else {
      join(network);
    }
  }

  Widget buttons(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
    child: Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: children,
    ),
  );

  Widget network(WifiNetwork network, NetworkConnectivityState state) {
    final control = ref.read(networkConnectivityProvider.notifier);
    final busy = state.busyNetworks.contains(network.identity);
    final asks = !network.saved && network.security.requiresPassword;
    final opened = open == network.identity && !busy;
    final name = network.ssid.isEmpty ? 'Hidden network' : network.ssid;
    return ScreenRow(
      key: ValueKey(network.identity),
      icon: Icon(signalIcon(network.strength), size: 20),
      label: name,
      detail: busy
          ? network.connected
                ? 'Disconnecting…'
                : 'Connecting…'
          : network.connected
          ? 'Connected'
          : !network.supported
          ? '${network.security.label} is not supported here'
          : network.saved
          ? 'Saved'
          : network.security == WifiSecurity.open
          ? 'Open network'
          : null,
      selected: network.connected,
      enabled: !busy && (network.connected || network.supported),
      onTap: () => pressed(network),
      trailing: network.connected
          ? const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(Icons.check, size: 20),
            )
          : network.security == WifiSecurity.open
          ? null
          : const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(Icons.lock_outline, size: 18),
            ),
      below: !opened
          ? null
          : asks && !network.connected
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LineInput(
                    label: 'Password',
                    controller: password,
                    obscure: !shown,
                    autofocus: true,
                    onSubmitted: (v) {
                      if (v.isNotEmpty) join(network, secret: v);
                    },
                    trailing: RoundButton(
                      shown
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      shown ? 'Hide password' : 'Show password',
                      () => setState(() => shown = !shown),
                      size: 32,
                      iconSize: 18,
                    ),
                  ),
                ),
                if (state.error case final error?)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ScreenNote(
                      aboutPassword(error) ? 'Wrong password' : error,
                      error: true,
                    ),
                  ),
                buttons([
                  PillButton('Cancel', () => toggle(network.identity)),
                  ValueListenableBuilder(
                    valueListenable: password,
                    builder: (_, value, _) => PillButton(
                      'Connect',
                      value.text.isEmpty
                          ? null
                          : () => join(network, secret: value.text),
                      kind: PillKind.filled,
                    ),
                  ),
                ]),
              ],
            )
          : buttons([
              if (network.saved)
                PillButton('Forget', () {
                  control.forget(network);
                  setState(() => open = null);
                }),
              if (network.connected)
                PillButton('Disconnect', () {
                  control.disconnect(network);
                  setState(() => open = null);
                }, kind: PillKind.filled)
              else
                PillButton(
                  'Connect',
                  () => join(network),
                  kind: PillKind.filled,
                ),
            ]),
    );
  }

  /// One row for each network socket. They say what the cable does and take no
  /// press, because Denial has nothing to set there.
  List<Widget> cables(CableState? cable) => [
    if (cable != null && cable.adapters.isNotEmpty) const PartTitle('Ethernet'),
    for (final adapter in cable?.adapters ?? const <CableAdapter>[])
      ScreenRow(
        key: ValueKey('cable-${adapter.name}'),
        icon: Icon(
          adapter.step == CableStep.unplugged
              ? Icons.link_off
              : Icons.lan_outlined,
          size: 20,
        ),
        label: cable!.adapters.length == 1
            ? 'Wired connection'
            : 'Wired connection (${adapter.name})',
        detail: adapter.step.label,
        selected: adapter.step == CableStep.connected,
      ),
  ];

  List<Widget> networks() {
    final state = ref.watch(networkConnectivityProvider);
    final s = state.snapshot;
    final cable = ref.watch(cableProvider).value;
    if (!s.serviceAvailable) {
      return [
        ...cables(cable),
        ScreenNote(
          state.initializing
              ? 'Checking…'
              : 'The network service is unavailable',
        ),
      ];
    }
    return [
      ...cables(cable),
      if (cable != null && !cable.available)
        const ScreenNote('The state of the cable is unavailable'),
      const PartTitle('Wi-Fi'),
      ...wifi(state),
    ];
  }

  List<Widget> wifi(NetworkConnectivityState state) {
    final summary = wifiSummary(state);
    if (!state.snapshot.wifiDeviceAvailable) {
      return const [ScreenNote('No Wi-Fi adapter')];
    }
    final radio = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SwitchRow(
        label: 'Wi-Fi',
        detail: summary.available && !state.radioChanging
            ? null
            : summary.detail,
        color: SidebarLook.of(context).block,
        value: summary.on,
        onChanged: !summary.available
            ? null
            : (v) {
                if (summary.busy) return;
                ref
                    .read(networkConnectivityProvider.notifier)
                    .setWirelessEnabled(v);
              },
      ),
    );
    if (!summary.on) return [radio];
    final networks = [...state.snapshot.networks]
      ..sort(
        (a, b) => a.connected != b.connected
            ? a.connected
                  ? -1
                  : 1
            : b.strength.compareTo(a.strength),
      );
    return [
      radio,
      if (state.error case final error? when open == null)
        ScreenNote(error, error: true),
      for (final item in networks) network(item, state),
      if (networks.isEmpty)
        ScreenNote(state.scanning ? 'Searching…' : 'No networks found'),
    ];
  }

  Widget device(BluetoothDeviceInfo device, BluetoothState state) {
    final control = ref.read(bluetoothProvider.notifier);
    final busy = state.busyDevices.contains(device.objectPath);
    return ScreenRow(
      key: ValueKey(device.objectPath),
      icon: Icon(deviceIcon(device.icon), size: 20),
      label: device.name,
      detail: busy
          ? 'Working…'
          : device.connected
          ? 'Connected'
          : device.paired
          ? 'Paired'
          : 'Not paired',
      selected: device.connected,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (device.paired && !device.connected)
            RoundButton(
              Icons.delete_outline,
              'Remove ${device.name}',
              busy ? null : () => control.remove(device),
              size: 32,
              iconSize: 18,
            ),
          PillButton(
            device.connected
                ? 'Disconnect'
                : device.paired
                ? 'Connect'
                : 'Pair',
            busy
                ? null
                : device.connected || device.paired
                ? () => control.toggleConnection(device)
                : () => control.pair(device),
            height: 32,
          ),
        ],
      ),
    );
  }

  Widget pairing(BluetoothPairingRequest request) {
    final control = ref.read(bluetoothProvider.notifier);
    final code = request.pinCode ?? request.passkey?.toString().padLeft(6, '0');
    void answer(bool accepted) {
      control.respondToPairing(
        accepted: accepted,
        response: accepted && request.kind.needsTextInput ? pin.text : null,
      );
      pin.clear();
    }

    return ScreenRow(
      key: ValueKey('pairing-${request.id}'),
      icon: const Icon(Icons.bluetooth_searching, size: 20),
      label: 'Pair with ${request.deviceName}?',
      detail: switch (request.kind) {
        BluetoothPairingRequestKind.displayPinCode ||
        BluetoothPairingRequestKind.displayPasskey =>
          'Type $code on the device',
        BluetoothPairingRequestKind.confirmation =>
          'Check that the device shows $code',
        _ when request.kind.needsTextInput =>
          'Enter the code that the device shows',
        _ => null,
      },
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (request.kind.needsTextInput)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LineInput(
                label: 'Code',
                controller: pin,
                autofocus: true,
                maxLength: 16,
                onSubmitted: (_) => answer(true),
              ),
            ),
          buttons([
            PillButton('Cancel pairing', () => answer(false)),
            if (!request.kind.informational)
              PillButton(
                'Confirm pairing',
                () => answer(true),
                kind: PillKind.filled,
              ),
          ]),
        ],
      ),
    );
  }

  List<Widget> bluetoothDevices() {
    final state = ref.watch(bluetoothProvider);
    final summary = bluetoothSummary(state);
    final own = [
      ...state.devices.where((d) => d.connected),
      ...state.devices.where((d) => d.paired && !d.connected),
    ];
    final near = state.devices
        .where((d) => !d.paired && !d.connected && d.named)
        .toList();
    return [
      if (state.error case final error?) ScreenNote(error, error: true),
      if (!summary.available)
        ScreenNote(summary.detail)
      else if (!summary.on)
        const ScreenNote('Bluetooth is off')
      else ...[
        if (state.pairingRequest case final request?) ...[
          const PartTitle('Pairing'),
          pairing(request),
        ],
        const PartTitle('Your devices'),
        for (final item in own) device(item, state),
        if (own.isEmpty) const ScreenNote('No devices yet'),
        const PartTitle('Nearby'),
        for (final item in near) device(item, state),
        if (near.isEmpty)
          ScreenNote(state.scanning ? 'Searching…' : 'No devices found'),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final wireless = ref.watch(networkConnectivityProvider);
    final radio = ref.watch(bluetoothProvider);
    final summary = bluetooth ? bluetoothSummary(radio) : wifiSummary(wireless);
    final scanning = bluetooth ? radio.scanning : wireless.scanning;
    return ScreenFrame(
      title: 'Connections',
      // Wi-Fi has its own switch in the list, beside what the cable does.
      corner: !bluetooth
          ? null
          : Pressable(
              label: 'Bluetooth',
              toggled: summary.on,
              onTap: !summary.available
                  ? null
                  : summary.busy
                  ? () {}
                  : () => ref
                        .read(bluetoothProvider.notifier)
                        .setPowered(!summary.on),
              child: SwitchFigure(summary.on, enabled: summary.available),
            ),
      actions: [
        PillButton(
          scanning ? 'Searching…' : 'Scan',
          !summary.on || scanning
              ? null
              : bluetooth
              ? ref.read(bluetoothProvider.notifier).scan
              : ref.read(networkConnectivityProvider.notifier).scan,
          icon: Icons.refresh,
        ),
        PillButton('Done', widget.onDone, kind: PillKind.filled),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedTabs(
            labels: const ['Network', 'Bluetooth'],
            selected: bluetooth ? 1 : 0,
            onSelected: (i) => setState(() {
              bluetooth = i == 1;
              open = null;
            }),
          ),
          ...bluetooth ? bluetoothDevices() : networks(),
        ],
      ),
    );
  }
}

/// BlueZ names icons after the desktop's icon theme.
IconData deviceIcon(String name) => switch (name) {
  _ when name.startsWith('audio') => Icons.headphones,
  _ when name.contains('mouse') => Icons.mouse_outlined,
  _ when name.contains('keyboard') => Icons.keyboard_outlined,
  _ when name.contains('gaming') => Icons.sports_esports_outlined,
  _ when name.startsWith('phone') => Icons.smartphone,
  _ when name.startsWith('computer') => Icons.computer,
  _ => Icons.bluetooth,
};

/// Every power profile that the computer offers.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final power = ref.watch(desktopPowerModesProvider);
    final offered = ref.watch(offeredProfilesProvider).value ?? const [];
    final profiles = offered.isEmpty
        ? const [
            PowerProfile.powerSave,
            PowerProfile.balanced,
            PowerProfile.performance,
          ]
        : offered;
    return ScreenFrame(
      title: 'Power profile',
      actions: [PillButton('Done', onDone, kind: PillKind.filled)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (power.error case final error?) ScreenNote(error, error: true),
          for (final profile in profiles)
            ScreenRow(
              icon: Icon(profileIcon(profile), size: 20),
              label: profileLabel(profile),
              selected: profile == power.systemProfile,
              enabled: power.systemAvailable && !power.systemChanging,
              onTap: () => ref
                  .read(desktopPowerModesProvider.notifier)
                  .selectSystemProfile(profile),
              trailing: profile == power.systemProfile
                  ? const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(Icons.check, size: 20),
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}
