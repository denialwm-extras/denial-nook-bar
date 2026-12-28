// SPDX-License-Identifier: GPL-3.0-only
/// The wired network: read from a stand-in for NetworkManager on a private
/// bus, and shown on the button and in Connections.
library;

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:licorice_nook_bar/cable.dart';
import 'package:licorice_nook_bar/controls.dart';
import 'package:licorice_nook_bar/look.dart';
import 'package:licorice_nook_bar/panel.dart';
import 'package:licorice_nook_bar/quick_buttons.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_test.dart' show Bus, home;
import 'fakes.dart';
import 'page_test.dart' show open, starts, tap;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const service = 'org.freedesktop.NetworkManager';
const device = '$service.Device';

/// One object of the stand-in. Every method call is kept.
class Part extends DBusObject {
  Part(String path, this.values) : super(DBusObjectPath(path));
  final Map<String, Map<String, DBusValue>> values;
  static final calls = <String>[];
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    calls.add(call.name);
    return DBusMethodErrorResponse.unknownMethod();
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(values[interface] ?? {});
  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      switch (values[interface]?[name]) {
        final value? => DBusGetPropertyResponse(value),
        null => DBusMethodErrorResponse.unknownProperty(),
      };
  Future<void> set(String interface, String name, DBusValue value) {
    values[interface]![name] = value;
    return emitPropertiesChanged(interface, changedProperties: {name: value});
  }
}

Part card(
  int number,
  String name,
  int type,
  int state, {
  bool plugged = true,
  String place = '/sys/devices/pci0000:00/net',
}) {
  return Part('/org/freedesktop/NetworkManager/Devices/$number', {
    device: {
      'DeviceType': DBusUint32(type),
      'State': DBusUint32(state),
      'Interface': DBusString(name),
      'Udi': DBusString('$place/$name'),
    },
    '$device.Wired': {'Carrier': DBusBoolean(plugged)},
  });
}

Part manager(String primary, List<Part> cards) =>
    Part('/org/freedesktop/NetworkManager', {
      service: {
        'PrimaryConnectionType': DBusString(primary),
        'Devices': DBusArray.objectPath([for (final c in cards) c.path]),
      },
    });

const ethernet = '802-3-ethernet', wireless = '802-11-wireless';
CableState cable(CableStep step, {String primary = ''}) =>
    CableState(adapters: [(name: 'eth0', step: step)], primary: primary);

NetworkSnapshot noCard({bool service = true}) => NetworkSnapshot(
  serviceAvailable: service,
  wifiDeviceAvailable: false,
  wirelessHardwareEnabled: true,
  wirelessEnabled: true,
  status: NetworkConnectivityStatus.disconnected,
  networks: const [],
  activeNetworkPath: null,
  devicePath: null,
  lastScan: 0,
  radioPermission: NetworkPermission.allowed,
  controlPermission: NetworkPermission.allowed,
  modifyPermission: NetworkPermission.allowed,
);

void main() {
  setUpAll(base.loadReviewFonts);

  group('NetworkManager', () {
    setUp(() {
      home = Directory.systemTemp.createTempSync('sidebar-cable');
      Part.calls.clear();
    });
    tearDown(() => home.deleteSync(recursive: true));

    Future<CableState> first(String primary, List<Part> cards) async {
      final bus = await Bus.start(service, [manager(primary, cards), ...cards]);
      return CableReader(bus.connect)
          .watch()
          .first
          .timeout(const Duration(seconds: 5));
    }

    for (final (state, plugged, step) in [
      (20, false, CableStep.unplugged),
      (20, true, CableStep.idle),
      (30, true, CableStep.idle),
      (40, true, CableStep.connecting),
      (90, true, CableStep.connecting),
      (100, true, CableStep.connected),
      (110, true, CableStep.idle),
      (120, true, CableStep.idle),
    ]) {
      test('State $state, plugged $plugged, is ${step.name}', () async {
        final now = await first('', [
          card(1, 'eth0', 1, state, plugged: plugged),
        ]);
        expect(now, cable(step));
      });
    }

    test('Only network cards that NetworkManager looks after count', () async {
      final now = await first(ethernet, [
        card(1, 'lo', 32, 100),
        card(2, 'eth1', 1, 20, plugged: false),
        card(3, 'wlan0', 2, 100),
        card(4, 'eth9', 1, 10),
        card(7, 'test0', 1, 100, place: '/sys/devices/virtual/net'),
        card(5, 'eth0', 1, 100),
        Part('/org/freedesktop/NetworkManager/Devices/6', {}),
      ]);
      expect(
        now,
        const CableState(
          adapters: [
            (name: 'eth0', step: CableStep.connected),
            (name: 'eth1', step: CableStep.unplugged),
          ],
          primary: ethernet,
        ),
      );
      expect(now.step, CableStep.connected);
      expect(Part.calls, isEmpty, reason: 'properties are read, no more');
    });

    test('Follows the cable, the route, and a restart of the service, '
        'but not the Wi-Fi signal', () async {
      final eth = card(1, 'eth0', 1, 100);
      final nm = manager(ethernet, [eth]);
      final point = Part('/org/freedesktop/NetworkManager/AccessPoint/1', {
        '$service.AccessPoint': {'Strength': const DBusByte(1)},
      });
      final bus = await Bus.start(service, [nm, eth, point]);
      final seen = <CableState>[];
      final listening = CableReader(bus.connect).watch().listen(seen.add);
      Future<void> sees(CableState state) async {
        final end = DateTime.now().add(const Duration(seconds: 5));
        while (seen.lastOrNull != state && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(seen.lastOrNull, state);
      }

      await sees(cable(CableStep.connected, primary: ethernet));
      eth.values['$device.Wired']!['Carrier'] = const DBusBoolean(false);
      await eth.set(device, 'State', const DBusUint32(20));
      await nm.set(service, 'PrimaryConnectionType', const DBusString(''));
      await sees(cable(CableStep.unplugged));
      await eth.set(device, 'State', const DBusUint32(70));
      await sees(cable(CableStep.connecting));

      // Read only when something else asks for it.
      eth.values[device]!['State'] = const DBusUint32(100);
      await point.set('$service.AccessPoint', 'Strength', const DBusByte(90));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(seen.last, cable(CableStep.connecting));
      await nm.set(
        service,
        'PrimaryConnectionType',
        const DBusString(ethernet),
      );
      await sees(cable(CableStep.connected, primary: ethernet));

      await bus.service.releaseName(service);
      await sees(const CableState.unavailable());
      await bus.service.requestName(service);
      await sees(cable(CableStep.connected, primary: ethernet));
      final count = seen.length;
      await listening.cancel();
      await eth.set(device, 'State', const DBusUint32(30));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, hasLength(count), reason: 'closed');
    });

    test(
      'Without the service or a bus nothing is said about the cable',
      () async {
        final bus = await Bus.start('org.example.Other', []);
        expect(
          await CableReader(bus.connect).watch().first,
          const CableState.unavailable(),
        );
        expect(const CableState.unavailable(), isNot(const CableState()));
        expect(
          await CableReader(
            () => DBusClient(DBusAddress.unix(path: '${home.path}/none')),
          ).watch().first,
          const CableState.unavailable(),
        );
      },
    );

    test('Closing right away leaves nothing behind', () async {
      final bus = await Bus.start(service, [manager('', [])]);
      final seen = <CableState>[];
      await CableReader(bus.connect).watch().listen(seen.add).cancel();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, isEmpty);
    });
  });

  test('What the network button says', () {
    NetworkConnectivityState state(
      NetworkSnapshot snapshot, {
      bool initializing = false,
      bool changing = false,
    }) => NetworkConnectivityState.initial().copyWith(
      snapshot: snapshot,
      initializing: initializing,
      radioChanging: changing,
    );
    final online = state(network(networks: [wifi('Test', connected: true)]));
    final offline = state(network());
    final off = state(network(enabled: false));
    final none = state(noCard());
    final silent = state(noCard(service: false));
    const wireless_ = NetworkFace.wifi, wired = NetworkFace.cable;
    const nothing = NetworkFace.none, unknown = NetworkFace.unknown;
    CableState two(CableStep a, CableStep b) => CableState(
      adapters: [(name: 'eth0', step: a), (name: 'eth1', step: b)],
    );
    for (final (cable, wifi, face, name, detail) in [
      // Both: the one with the default route, or else the cable.
      (
        cable(CableStep.connected, primary: ethernet),
        online,
        wired,
        'Ethernet',
        'Wi-Fi also on',
      ),
      (
        cable(CableStep.connected, primary: wireless),
        online,
        wireless_,
        'Wi-Fi',
        'Cable also on',
      ),
      (cable(CableStep.connected), online, wired, 'Ethernet', 'Wi-Fi also on'),
      // The radio alone is not a connection.
      (
        cable(CableStep.connected, primary: ethernet),
        offline,
        wired,
        'Ethernet',
        'Connected',
      ),
      (cable(CableStep.connected), off, wired, 'Ethernet', 'Connected'),
      (cable(CableStep.connected), none, wired, 'Ethernet', 'Connected'),
      // One socket in use is enough.
      (
        two(CableStep.unplugged, CableStep.connected),
        none,
        wired,
        'Ethernet',
        'Connected',
      ),
      // Wi-Fi alone.
      (
        cable(CableStep.unplugged, primary: wireless),
        online,
        wireless_,
        'Wi-Fi',
        'Test',
      ),
      (cable(CableStep.connecting), online, wireless_, 'Wi-Fi', 'Test'),
      (const CableState(), online, wireless_, 'Wi-Fi', 'Test'),
      (null, online, wireless_, 'Wi-Fi', 'Test'),
      (const CableState.unavailable(), online, wireless_, 'Wi-Fi', 'Test'),
      // Neither, with a Wi-Fi card: its switch stays.
      (cable(CableStep.connecting), offline, wired, 'Ethernet', 'Connecting…'),
      (
        cable(CableStep.unplugged),
        offline,
        wireless_,
        'Wi-Fi',
        'Not connected',
      ),
      (cable(CableStep.unplugged), off, wireless_, 'Wi-Fi', 'Off'),
      (cable(CableStep.idle), off, wireless_, 'Wi-Fi', 'Off'),
      (const CableState(), off, wireless_, 'Wi-Fi', 'Off'),
      // Neither, without one.
      (cable(CableStep.unplugged), none, nothing, 'No network', 'Unplugged'),
      (cable(CableStep.idle), none, nothing, 'No network', 'Not connected'),
      (
        two(CableStep.unplugged, CableStep.idle),
        none,
        nothing,
        'No network',
        'Not connected',
      ),
      (const CableState(), none, nothing, 'No network', 'No adapter'),
      // Nothing is known.
      (const CableState.unavailable(), none, unknown, 'Network', 'Unavailable'),
      (
        const CableState.unavailable(),
        silent,
        unknown,
        'Network',
        'Unavailable',
      ),
      (cable(CableStep.unplugged), silent, unknown, 'Network', 'Unavailable'),
      (null, none, unknown, 'Network', 'Checking…'),
      (
        cable(CableStep.unplugged),
        state(noCard(service: false), initializing: true),
        unknown,
        'Network',
        'Checking…',
      ),
    ]) {
      expect(networkButton(wifi, cable), (
        face: face,
        name: name,
        detail: detail,
      ), reason: '${cable?.step} ${cable?.primary} $name $detail');
    }
    expect(
      networkButton(
        state(
          network(networks: [wifi('Test', connected: true)]),
          changing: true,
        ),
        cable(CableStep.connected, primary: wireless),
      ).detail,
      'Turning off…',
    );
  });

  group('Panel', () {
    /// The panel, with [cables] to change the cable while it is open.
    Future<(FakeNetwork, StreamController<CableState>)> show(
      WidgetTester t,
      CableState first,
      NetworkSnapshot wifi,
    ) async {
      t.view
        ..physicalSize = const Size(520, 960)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final cables = StreamController<CableState>()..add(first);
      final c = r.container(network: wifi, cable: cables.stream);
      addTearDown(c.dispose);
      await t.pumpWidget(
        r.app(
          c,
          SidebarPanel(services: r.Services()),
          size: const Size(520, 960),
        ),
      );
      addTearDown(sidebar.close);
      await open(t);
      return (
        c.read(networkConnectivityProvider.notifier) as FakeNetwork,
        cables,
      );
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    /// The texts of the network screen, once it is open.
    void says(List<String> present, List<String> absent) {
      final screen = find.byType(ScreenOverlay);
      expect(screen, findsOneWidget);
      Finder text(String t) =>
          find.descendant(of: screen, matching: find.text(t));
      for (final t in present) {
        expect(text(t), findsWidgets, reason: t);
      }
      for (final t in absent) {
        expect(text(t), findsNothing, reason: t);
      }
      expect(find.textContaining('Online'), findsNothing);
    }

    testWidgets('On cable, no press on the page switches Wi-Fi', (t) async {
      final (net, _) = await show(
        t,
        cable(CableStep.connected, primary: ethernet),
        network(networks: [wifi('Test network', connected: true)]),
      );
      final tile = base.pressable('Ethernet, Wi-Fi also on');
      expect(tile, findsOneWidget);
      expect(starts('Wi-Fi'), findsNothing);
      expect(starts('Turn Wi-Fi'), findsNothing);
      expect(starts('Turn Ethernet'), findsNothing);
      expect(find.byIcon(Icons.wifi), findsNothing);
      // The icon has nothing to press of its own.
      final icon = find.byIcon(Icons.lan_outlined);
      expect(
        find.ancestor(of: icon, matching: find.byType(Pressable)),
        findsOneWidget,
      );
      expect(
        t.widget<Icon>(icon).color,
        SidebarLook.of(t.element(icon)).accent,
      );
      await t.tapAt(t.getCenter(icon));
      await r.settle(t);
      await r.settle(t);
      expect(net.calls.where((c) => c.startsWith('radio')), isEmpty);
      says(
        ['Network', 'Ethernet', 'Wired connection', 'Connected', 'Wi-Fi'],
        ['eth0', 'No Wi-Fi adapter'],
      );
      says(['Test network'], []);
      // The cable is a sentence, Wi-Fi has the switch.
      expect(base.pressable('Wired connection, Connected'), findsNothing);
      await tap(t, 'Wi-Fi');
      expect(net.calls, ['radio false']);
      await close(t);
    });

    testWidgets('Without a Wi-Fi card', (t) async {
      final (_, cables) = await show(
        t,
        cable(CableStep.connected, primary: ethernet),
        noCard(),
      );
      final place = t.getRect(base.pressable('Ethernet, Connected'));
      await tap(t, 'Ethernet, Connected');
      says(['Ethernet', 'Wired connection', 'No Wi-Fi adapter'], []);
      expect(find.byType(SwitchFigure), findsOneWidget, reason: 'fullscreen');

      // The screen stays open while the cable goes.
      for (final (now, texts, gone) in [
        (
          cable(CableStep.unplugged),
          ['Wired connection', 'Cable unplugged'],
          <String>[],
        ),
        (cable(CableStep.idle), ['Not connected'], ['Cable unplugged']),
        (
          const CableState(),
          ['No Wi-Fi adapter'],
          ['Ethernet', 'Wired connection', 'Cable unplugged'],
        ),
        (
          const CableState.unavailable(),
          ['The state of the cable is unavailable'],
          ['Ethernet', 'Cable unplugged', 'Connected'],
        ),
        (
          CableState(
            adapters: [
              (name: 'eth0', step: CableStep.connected),
              (name: 'eth1', step: CableStep.unplugged),
            ],
          ),
          ['Wired connection (eth0)', 'Wired connection (eth1)'],
          ['Wired connection'],
        ),
      ]) {
        cables.add(now);
        await r.settle(t);
        says(texts, gone);
      }
      await tap(t, 'Done');
      for (final (now, label, icon) in [
        (cable(CableStep.unplugged), 'No network, Unplugged', Icons.link_off),
        (cable(CableStep.idle), 'No network, Not connected', Icons.link_off),
        (
          cable(CableStep.connecting),
          'Ethernet, Connecting…',
          Icons.lan_outlined,
        ),
        (const CableState(), 'No network, No adapter', Icons.link_off),
        (
          const CableState.unavailable(),
          'Network, Unavailable',
          Icons.help_outline,
        ),
      ]) {
        cables.add(now);
        await r.settle(t);
        expect(base.pressable(label), findsOneWidget);
        expect(t.getRect(base.pressable(label)), place, reason: label);
        expect(find.byIcon(icon), findsOneWidget);
        expect(t.widget<Icon>(find.byIcon(icon)).color, isNull, reason: label);
      }
      await close(t);
    });

    testWidgets('Without NetworkManager the screen claims nothing', (t) async {
      await show(t, const CableState.unavailable(), noCard(service: false));
      await tap(t, 'Network, Unavailable');
      says(
        ['The network service is unavailable'],
        ['Ethernet', 'Wi-Fi', 'No Wi-Fi adapter', 'Cable unplugged'],
      );
      await close(t);
    });

    testWidgets('Wi-Fi off or idle keeps its switch without a cable', (
      t,
    ) async {
      for (final (snapshot, label, press, call) in [
        (network(enabled: false), 'Wi-Fi, Off', 'Turn Wi-Fi on', 'radio true'),
        (network(), 'Wi-Fi, Not connected', 'Turn Wi-Fi off', 'radio false'),
      ]) {
        final (net, _) = await show(t, cable(CableStep.unplugged), snapshot);
        expect(base.pressable(label), findsOneWidget);
        await tap(t, press);
        expect(net.calls, [call]);
        await close(t);
        sidebar.close();
      }
    });

    testWidgets('The cable comes and goes while the panel is open', (t) async {
      final (net, cables) = await show(
        t,
        cable(CableStep.unplugged, primary: wireless),
        network(networks: [wifi('Test network', connected: true)]),
      );
      expect(base.pressable('Wi-Fi, Test network'), findsOneWidget);
      cables.add(cable(CableStep.connecting, primary: wireless));
      await r.settle(t);
      expect(base.pressable('Wi-Fi, Test network'), findsOneWidget);
      cables.add(cable(CableStep.connected, primary: ethernet));
      await r.settle(t);
      expect(base.pressable('Ethernet, Wi-Fi also on'), findsOneWidget);
      cables.add(cable(CableStep.connected, primary: wireless));
      await r.settle(t);
      expect(base.pressable('Wi-Fi, Cable also on'), findsOneWidget);
      expect(base.pressable('Turn Wi-Fi off'), findsOneWidget);
      cables.add(cable(CableStep.unplugged, primary: wireless));
      await r.settle(t);
      expect(base.pressable('Wi-Fi, Test network'), findsOneWidget);
      await tap(t, 'Turn Wi-Fi off');
      expect(net.calls, ['radio false']);
      await close(t);
    });
  });
}
