// SPDX-License-Identifier: GPL-3.0-only
/// Asks the desktop portal for a folder. The system decides which dialog
/// answers; this plugin has none of its own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

/// There is no portal, or it failed. Not used when the user cancels.
class PortalException implements Exception {
  const PortalException();
}

abstract interface class FolderPicker {
  /// The chosen folder, or null when the user cancelled. [onAsked] runs once
  /// the portal has taken the request.
  Future<String?> pick({
    required String current,
    required void Function() onAsked,
  });

  /// Takes the request back. [pick] then answers null.
  void cancel();
}

class PortalFolderPicker implements FolderPicker {
  PortalFolderPicker([this.connect = _session]);
  final DBusClient Function() connect;
  static DBusClient _session() => DBusClient.session(introspectable: false);

  static const _name = 'org.freedesktop.portal.Desktop';
  static const _request = 'org.freedesktop.portal.Request';
  static var _count = 0;
  Completer<String?>? _waiting;
  Future<void> Function()? _close;

  @override
  Future<String?> pick({
    required String current,
    required void Function() onAsked,
  }) async {
    if (_waiting != null) throw const PortalException();
    final answer = _waiting = Completer<String?>();
    // Nobody may be waiting for it yet when it fails.
    answer.future.ignore();
    void fail() {
      if (!answer.isCompleted) answer.completeError(const PortalException());
    }

    DBusClient? client;
    final listening = <StreamSubscription<Object?>>[];
    try {
      client = connect();
      final bus = client;
      // Connects first: what is listened to before that fails unseen.
      await bus.ping().timeout(const Duration(seconds: 5));
      final token = 'licorice_nook_bar_${pid}_${_count++}';
      final sender = bus.uniqueName.substring(1).replaceAll('.', '_');
      final paths = {'/org/freedesktop/portal/desktop/request/$sender/$token'};
      final early = <DBusSignal>[];
      void answered(DBusSignal signal) {
        if (answer.isCompleted) return;
        if (!paths.contains(signal.path.value)) {
          // An old portal uses a path that is known only after the call.
          early.add(signal);
          return;
        }
        try {
          final code = signal.values[0].asUint32();
          if (code == 1) return answer.complete(null);
          if (code != 0) return fail();
          final results = signal.values[1].asStringVariantDict();
          final uri = Uri.parse(results['uris']!.asStringArray().first);
          if (uri.scheme != 'file' || uri.host.isNotEmpty) return fail();
          answer.complete(uri.toFilePath());
        } on Object {
          fail();
        }
      }

      listening
        ..add(
          DBusSignalStream(
            bus,
            sender: _name,
            interface: _request,
            name: 'Response',
          ).listen(answered, onError: (_) => fail(), onDone: fail),
        )
        ..add(
          bus.nameOwnerChanged.listen(
            (event) {
              if (event.name == _name && event.newOwner == null) fail();
            },
            onError: (_) => fail(),
            onDone: fail,
          ),
        );
      final reply = await bus
          .callMethod(
            destination: _name,
            path: DBusObjectPath('/org/freedesktop/portal/desktop'),
            interface: 'org.freedesktop.portal.FileChooser',
            name: 'OpenFile',
            values: [
              const DBusString(''),
              const DBusString('Choose folder'),
              DBusDict.stringVariant({
                'handle_token': DBusString(token),
                'directory': const DBusBoolean(true),
                'modal': const DBusBoolean(true),
                if (await Directory(current).exists())
                  'current_folder': DBusArray.byte([
                    ...utf8.encode(current),
                    0,
                  ]),
              }),
            ],
            replySignature: DBusSignature('o'),
          )
          .timeout(const Duration(seconds: 25));
      final handle = reply.values.single.asObjectPath();
      paths.add(handle.value);
      _close = () => bus.callMethod(
        destination: _name,
        path: handle,
        interface: _request,
        name: 'Close',
        replySignature: DBusSignature(''),
      );
      early.toList().forEach(answered);
      if (!answer.isCompleted) onAsked();
      return await answer.future;
    } on Object {
      if (answer.isCompleted) return await answer.future;
      throw const PortalException();
    } finally {
      _waiting = null;
      _close = null;
      for (final subscription in listening) {
        unawaited(subscription.cancel().catchError((_) {}));
      }
      unawaited(client?.close().catchError((_) {}));
    }
  }

  @override
  void cancel() {
    unawaited(_close?.call().catchError((_) {}));
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) waiting.complete(null);
  }
}
