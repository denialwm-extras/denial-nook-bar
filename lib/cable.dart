// SPDX-License-Identifier: GPL-3.0-only
/// The wired network, which Denial's own network service does not report.
///
/// Reads NetworkManager on the system bus and never changes anything there.
library;

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// From the least to the most useful one.
enum CableStep {
  unplugged('Cable unplugged'),
  idle('Not connected'),
  connecting('Connecting…'),
  connected('Connected');

  const CableStep(this.label);
  final String label;
}

typedef CableAdapter = ({String name, CableStep step});

@immutable
class CableState {
  const CableState({this.adapters = const [], this.primary = ''})
    : available = true;

  /// NetworkManager does not answer, so nothing is known about the cable.
  const CableState.unavailable()
    : adapters = const [],
      primary = '',
      available = false;
  final bool available;

  /// The network sockets of this computer, without virtual ones.
  final List<CableAdapter> adapters;

  /// NetworkManager's type of the connection with the default route, or empty.
  final String primary;

  /// Whether Wi-Fi has the default route.
  bool get wifiFirst => primary == '802-11-wireless';

  /// The best of all adapters, or null without one.
  CableStep? get step => adapters.isEmpty
      ? null
      : adapters.map((a) => a.step).reduce((a, b) => a.index > b.index ? a : b);

  @override
  bool operator ==(Object other) =>
      other is CableState &&
      other.available == available &&
      other.primary == primary &&
      listEquals(other.adapters, adapters);
  @override
  int get hashCode => Object.hash(available, primary, Object.hashAll(adapters));
}

class CableReader {
  const CableReader([this.connect = _system]);
  final DBusClient Function() connect;
  static DBusClient _system() => DBusClient.system(introspectable: false);

  static const _name = 'org.freedesktop.NetworkManager';
  static const _device = '$_name.Device';
  static const _wired = '$_device.Wired';
  static final _path = DBusObjectPath('/org/freedesktop/NetworkManager');
  static const _patience = Duration(seconds: 5);

  static Future<CableState> _read(DBusClient bus) async {
    // Asking a service that is not there could start it.
    if (!await bus.nameHasOwner(_name)) return const CableState.unavailable();
    DBusRemoteObject at(DBusObjectPath path) =>
        DBusRemoteObject(bus, name: _name, path: path);
    final all = await at(_path).getAllProperties(_name);
    final found = await Future.wait([
      for (final path in all['Devices']!.asObjectPathArray())
        _adapter(at(path)),
    ]);
    return CableState(
      adapters: found.nonNulls.toList()
        ..sort((a, b) => a.name.compareTo(b.name)),
      primary: all['PrimaryConnectionType']!.asString(),
    );
  }

  /// Null for anything but a real network card that NetworkManager looks
  /// after.
  static Future<CableAdapter?> _adapter(DBusRemoteObject device) async {
    try {
      final all = await device.getAllProperties(_device);
      final state = all['State']!.asUint32();
      // Its place in the system says whether there is hardware behind it.
      final place = all['Udi']?.asString() ?? '';
      if (all['DeviceType']!.asUint32() != 1 ||
          state < 20 ||
          place.startsWith('/sys/devices/virtual/')) {
        return null;
      }
      return (
        name: all['Interface']!.asString(),
        step: switch (state) {
          // Not available. Mostly, but not always, because of the cable.
          20 =>
            (await device.getProperty(_wired, 'Carrier')).asBoolean()
                ? CableStep.idle
                : CableStep.unplugged,
          >= 40 && <= 90 => CableStep.connecting,
          100 => CableStep.connected,
          _ => CableStep.idle,
        },
      );
    } on Object {
      // It went away in the middle of the question.
      return null;
    }
  }

  /// The state now, then again after each change, or that NetworkManager does
  /// not answer. Cancelling closes the connection.
  Stream<CableState> watch() {
    late final StreamController<CableState> controller;
    final listening = <StreamSubscription<Object?>>[];
    DBusClient? client;
    Timer? debounce;
    var closed = false;
    var generation = 0;

    Future<void> refresh(DBusClient bus) async {
      final request = ++generation;
      CableState found;
      try {
        found = await _read(bus).timeout(_patience);
      } on Object {
        found = const CableState.unavailable();
      }
      if (!closed && request == generation) controller.add(found);
    }

    Future<void> start() async {
      try {
        final bus = client = connect();
        // Connects first: what is listened to before that fails unseen. The
        // system bus answers this question, but may refuse a ping.
        await bus.nameHasOwner(_name).timeout(_patience);
        if (closed) return;
        void changed() {
          debounce?.cancel();
          debounce = Timer(
            const Duration(milliseconds: 50),
            () => refresh(bus),
          );
        }

        listening
          ..add(
            DBusSignalStream(
              bus,
              sender: _name,
              interface: 'org.freedesktop.DBus.Properties',
              name: 'PropertiesChanged',
              pathNamespace: _path,
            ).listen((signal) {
              // Wi-Fi signal strength changes all the time and is left out.
              if (signal.values.firstOrNull case DBusString(
                value: _name || _device || _wired,
              )) {
                changed();
              }
            }, onError: (Object _) {}),
          )
          ..add(
            bus.nameOwnerChanged.listen((event) {
              if (event.name == _name) changed();
            }, onError: (Object _) {}),
          );
        await refresh(bus);
      } on Object {
        if (!closed) controller.add(const CableState.unavailable());
      }
    }

    controller = StreamController<CableState>(
      onListen: start,
      onCancel: () async {
        closed = true;
        debounce?.cancel();
        try {
          for (final subscription in listening) {
            await subscription.cancel();
          }
          await client?.close();
        } on Object {
          // The bus went away first.
        }
      },
    );
    return controller.stream.distinct();
  }
}

final cableProvider = StreamProvider.autoDispose<CableState>(
  (_) => const CableReader().watch(),
);
