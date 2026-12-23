// SPDX-License-Identifier: GPL-3.0-only
/// Finds the Wayland display of the shell this plugin runs in.
library;

import 'dart:convert';
import 'dart:io';

/// The value of `WAYLAND_DISPLAY` for a program that this plugin starts.
///
/// The shell runs inside the compositor, which opens the display and tells
/// only the programs it starts itself. So this takes the socket in the runtime
/// directory that this very process listens on, and never guesses from names,
/// which could be of another session. A value in [environment] comes second:
/// for a compositor in a window, it names the display around it.
Future<String?> waylandDisplay(
  Map<String, String> environment, {
  String proc = '/proc',
}) async {
  final given = environment['WAYLAND_DISPLAY'] ?? '';
  final own = await _ownDisplay(environment, proc);
  return own ?? (given.isEmpty ? null : given);
}

Future<String?> _ownDisplay(
  Map<String, String> environment,
  String proc,
) async {
  final runtime = environment['XDG_RUNTIME_DIR'] ?? '';
  if (!runtime.startsWith('/')) return null;
  try {
    // Flags 00010000: it accepts connections, and is not one of them.
    final line = RegExp(
      r'^\S+ \S+ \S+ 00010000 \S+ \S+ +(\d+) '
      '${RegExp.escape(runtime)}'
      r'/(wayland-\d+)$',
    );
    final names = <String, String>{
      for (final text in const LineSplitter().convert(
        latin1.decode(await File('$proc/net/unix').readAsBytes()),
      ))
        if (line.firstMatch(text) case final match?)
          'socket:[${match[1]}]': match[2]!,
    };
    if (names.isEmpty) return null;
    await for (final fd in Directory(
      '$proc/self/fd',
    ).list(followLinks: false)) {
      try {
        final name = names[await Link(fd.path).target()];
        if (name != null) return name;
      } on FileSystemException {
        // Closed meanwhile.
      }
    }
  } on FileSystemException {
    // Not found.
  }
  return null;
}
