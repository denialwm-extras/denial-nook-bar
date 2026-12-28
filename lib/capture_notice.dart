// SPDX-License-Identifier: GPL-3.0-only
/// The desktop notification after a capture.
library;

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import 'recorder.dart' show defaultSignals;

abstract interface class CaptureNotices {
  /// False when the notification could not be shown.
  Future<bool> show({
    required String title,
    required String detail,
    required Duration length,
    bool failed,
    String? action,
    void Function()? onAction,
  });

  /// Takes the last one off the screen.
  Future<void> clear();
}

class DesktopCaptureNotices implements CaptureNotices {
  DesktopCaptureNotices([this.connect = _session]);
  final DBusClient Function() connect;
  static DBusClient _session() => DBusClient.session(introspectable: false);

  static const _name = 'org.freedesktop.Notifications';
  static final _path = DBusObjectPath('/org/freedesktop/Notifications');
  static const _patience = Duration(seconds: 5);

  /// The connection of the notice on screen, kept to hear of its button.
  ({DBusClient bus, int id, List<StreamSubscription<Object?>> listening})?
  _shown;

  Future<void> _drop(
    DBusClient bus,
    List<StreamSubscription<Object?>> listening,
  ) async {
    try {
      for (final subscription in listening) {
        await subscription.cancel();
      }
      await bus.close();
    } on Object {
      // The bus went away first.
    }
  }

  @override
  Future<bool> show({
    required String title,
    required String detail,
    required Duration length,
    bool failed = false,
    String? action,
    void Function()? onAction,
  }) async {
    await clear();
    DBusClient? client;
    final listening = <StreamSubscription<Object?>>[];
    try {
      client = connect();
      final bus = client;
      await bus.ping().timeout(_patience);
      int? id;
      // The answer may come before the id does.
      final early = <DBusSignal>[];
      void heard(DBusSignal signal) {
        if (id == null) {
          early.add(signal);
          return;
        }
        if (signal.values.isEmpty ||
            signal.values.first is! DBusUint32 ||
            signal.values.first.asUint32() != id) {
          return;
        }
        if (signal.name == 'ActionInvoked') {
          onAction?.call();
        } else if (signal.name == 'NotificationClosed') {
          if (_shown?.id == id) _shown = null;
          // Some services close it just before they tell of the button.
          Timer(const Duration(seconds: 1), () => _drop(bus, listening));
        }
      }

      listening.add(
        DBusSignalStream(
          bus,
          sender: _name,
          interface: _name,
          path: _path,
        ).listen(heard, onError: (_) {}),
      );
      final reply = await bus
          .callMethod(
            destination: _name,
            path: _path,
            interface: _name,
            name: 'Notify',
            values: [
              const DBusString('Nook Bar for Denial'),
              const DBusUint32(0),
              DBusString(failed ? 'dialog-error' : 'camera-photo'),
              DBusString(title),
              DBusString(detail),
              DBusArray.string([
                if (action != null) ...['open', action],
              ]),
              DBusDict.stringVariant({'urgency': const DBusByte(1)}),
              DBusInt32(length.inMilliseconds),
            ],
            replySignature: DBusSignature('u'),
          )
          .timeout(_patience);
      id = reply.values.single.asUint32();
      _shown = (bus: bus, id: id, listening: listening);
      early.toList().forEach(heard);
      return true;
    } on Object {
      if (client != null) unawaited(_drop(client, listening));
      return false;
    }
  }

  @override
  Future<void> clear() async {
    final shown = _shown;
    _shown = null;
    if (shown == null) return;
    try {
      await shown.bus
          .callMethod(
            destination: _name,
            path: _path,
            interface: _name,
            name: 'CloseNotification',
            values: [DBusUint32(shown.id)],
            replySignature: DBusSignature(''),
          )
          .timeout(_patience);
    } on Object {
      // Already closed.
    }
    await _drop(shown.bus, shown.listening);
  }
}

/// Becomes "$@" with the signals that Denial holds back as they usually are,
/// if env can do that. The file manager would otherwise not hear of the end of
/// the session.
const _asUsual =
    r'/usr/bin/env "$0" true 2>/dev/null && exec /usr/bin/env "$0" "$@"; '
    r'exec "$@"';

/// Opens [folder] in the file manager that the system chose for folders, on
/// the Wayland [display] of this shell.
Future<bool> openFolder(String folder, {String? display}) async {
  try {
    final process = await Process.start(
      '/bin/sh',
      ['-c', _asUsual, defaultSignals, '/usr/bin/xdg-open', folder],
      environment: {'WAYLAND_DISPLAY': ?display},
      mode: ProcessStartMode.detached,
    );
    return process.pid > 0;
  } on ProcessException {
    return false;
  }
}
