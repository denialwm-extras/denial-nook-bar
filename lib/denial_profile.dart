// SPDX-License-Identifier: GPL-3.0-only
/// Reads the name and photo of Denial's own user profile. Never writes there.
///
/// The files are internal to Denial's desktop and have no public API, so
/// anything unexpected means no name or no photo. The rules repeat those of v0.7.7
/// (`desktop_profile_store.dart`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denial_flutter_sdk/environment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _maxDocument = 64 * 1024;
const _maxAvatar = 2 * 1024 * 1024;
final _avatarName = RegExp(r'^avatar-[0-9]+-[0-9]+\.png$');

/// Null when the environment names no usable configuration directory.
Directory? denialProfileDirectory(Map<String, String> environment) {
  final xdg = environment['XDG_CONFIG_HOME'] ?? '';
  final home = environment['HOME'] ?? '';
  final config = xdg.startsWith('/')
      ? xdg
      : home.startsWith('/')
      ? '$home/.config'
      : null;
  return config == null
      ? null
      : Directory('$config/denial/plugins/denial_desktop/profile');
}

/// Each is empty when there is none or a check fails. The photo is a path.
typedef DenialProfile = ({String name, String photo});

class DenialProfileReader {
  const DenialProfileReader(this.directory);
  final Directory directory;

  static const _none = (name: '', photo: '');

  Future<DenialProfile> read() async {
    try {
      final document = File('${directory.path}/profile.json');
      if (!await _fits(document, _maxDocument)) return _none;
      final value = jsonDecode(await document.readAsString());
      if (value is! Map || value['schema'] != 1) return _none;
      final name = value['displayName'];
      return (
        name: name is String && _validName(name) ? name.trim() : '',
        photo: await _photo(value['avatar']),
      );
    } on Object {
      return _none;
    }
  }

  static bool _validName(String name) =>
      name.runes.length <= 200 && !name.contains(RegExp(r'[\x00-\x1f\x7f]'));

  Future<String> _photo(Object? name) async {
    if (name is! String || !_avatarName.hasMatch(name)) return '';
    final photo = File('${directory.path}/$name');
    try {
      return await _fits(photo, _maxAvatar) ? photo.path : '';
    } on Object {
      return '';
    }
  }

  /// A regular file, not a link, that is neither empty nor above [limit].
  static Future<bool> _fits(File file, int limit) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    final length = await file.length();
    return length > 0 && length <= limit;
  }

  /// The nearest directory that exists. Denial creates its own only when the
  /// user first saves a profile, and this plugin must not.
  Future<Directory> _nearest() async {
    var found = directory;
    while (!await found.exists() && found.path != found.parent.path) {
      found = found.parent;
    }
    return found;
  }

  /// The profile now, then again after each change. Cancelling stops watching.
  Stream<DenialProfile> watch() {
    late final StreamController<DenialProfile> controller;
    StreamSubscription<FileSystemEvent>? events;
    Timer? debounce;
    String? watched;
    var closed = false;
    var generation = 0;

    Future<void> refresh() async {
      final request = ++generation;
      bool stale() => closed || request != generation;
      try {
        // Watch before reading, so a save in between is not missed.
        while (true) {
          final nearest = await _nearest();
          if (stale()) return;
          if (nearest.path == watched) break;
          await events?.cancel();
          if (stale()) return;
          watched = nearest.path;
          void changed() {
            debounce?.cancel();
            debounce = Timer(const Duration(milliseconds: 50), refresh);
          }

          events = nearest.watch().listen(
            (_) => changed(),
            onError: (Object _) {},
            // The directory went away: look for the nearest one again.
            onDone: () {
              watched = null;
              if (!closed) changed();
            },
          );
        }
      } on Object {
        // No watch is possible. The current profile can still be read.
        watched = null;
      }
      final profile = await read();
      if (!stale()) controller.add(profile);
    }

    controller = StreamController<DenialProfile>(
      onListen: refresh,
      onCancel: () async {
        closed = true;
        debounce?.cancel();
        await events?.cancel();
      },
    );
    return controller.stream.distinct();
  }
}

final denialProfileProvider = StreamProvider.autoDispose<DenialProfile>((ref) {
  final directory = denialProfileDirectory(
    ref.watch(startupEnvironmentProvider).values,
  );
  return directory == null
      ? Stream.value(DenialProfileReader._none)
      : DenialProfileReader(directory).watch();
});

/// The name to show: the one typed in this plugin's settings, then the one in
/// Denial's profile, then the account's, as Denial does. Empty until the
/// profile was read, so no other name flashes up first.
String shownName(
  String own,
  AsyncValue<DenialProfile> profile,
  Map<String, String> environment,
) {
  if (own.trim().isEmpty && profile.isLoading && !profile.hasValue) return '';
  return [
    own,
    profile.value?.name ?? '',
    environment['USER'] ?? '',
    environment['LOGNAME'] ?? '',
  ].map((n) => n.trim()).firstWhere((n) => n.isNotEmpty, orElse: () => 'User');
}
