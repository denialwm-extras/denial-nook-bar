// SPDX-License-Identifier: GPL-3.0-only
/// Runs grim and slurp. Every argument goes as it is, never through a shell.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'capture_files.dart';
import 'wayland_socket.dart';

/// Of the free drag: what covers the screen, and the line around the area.
class RegionColors {
  const RegionColors({required this.cover, required this.border});
  final Color cover;
  final Color border;
}

/// What is read of the screen: one monitor, or an area over all of them.
class ScreenPart {
  const ScreenPart.monitor(String this.monitor) : area = null;
  const ScreenPart.region(String this.area) : monitor = null;
  final String? monitor;

  /// As `x,y WxH`, in the coordinates that slurp and grim share.
  final String? area;
}

abstract interface class CaptureTools {
  /// Lets the user drag an area. Null when it was cancelled, or for a click
  /// without a drag.
  Future<String?> selectRegion(RegionColors colors);
  void cancelSelection();

  /// Writes a PNG over [file].
  Future<void> shoot(ScreenPart part, File file);

  void dispose();
}

String _hex(Color color) {
  final argb = color.toARGB32();
  final rgba = (argb & 0xffffff) << 8 | argb >> 24;
  return '#${rgba.toRadixString(16).padLeft(8, '0')}';
}

/// The area that slurp printed, or null when it is too small to be a drag.
String? draggedArea(String output) {
  final match = RegExp(r'^(-?\d+),(-?\d+) (\d+)x(\d+)$')
      .firstMatch(output.trim());
  if (match == null) throw const CaptureException(CaptureProblem.screen);
  // A click without a drag still gives a rectangle, the smallest there is.
  if (int.parse(match[3]!) < 4 || int.parse(match[4]!) < 4) return null;
  return match[0];
}

class ScreenshotTools implements CaptureTools {
  ScreenshotTools(
    this.environment, {
    this.grim = '/usr/bin/grim',
    this.slurp = '/usr/bin/slurp',
    this.patience = const Duration(seconds: 15),
    this.proc = '/proc',
  });
  final Map<String, String> environment;
  final String grim, slurp, proc;

  /// How long grim may take.
  final Duration patience;
  Process? _selection;
  final _running = <Process>{};
  bool _cancelled = false, _disposed = false;

  Future<Process> _start(String program, List<String> arguments) async {
    final display = await waylandDisplay(environment, proc: proc);
    if (display == null || _disposed) {
      throw const CaptureException(CaptureProblem.screen);
    }
    final Process process;
    try {
      process = await Process.start(
        program,
        arguments,
        environment: {'WAYLAND_DISPLAY': display},
      );
    } on ProcessException {
      throw const CaptureException(CaptureProblem.missing);
    }
    _running.add(process);
    unawaited(process.exitCode.whenComplete(() => _running.remove(process)));
    if (_disposed) _end(process);
    // It may be gone already, which its exit code tells.
    process.stdin.done.ignore();
    unawaited(process.stdin.close().catchError((_) {}));
    return process;
  }

  /// Denial holds SIGTERM back in what it starts, so that would do nothing.
  /// Neither program has anything to finish.
  static void _end(Process process) => process.kill(ProcessSignal.sigkill);

  static Future<String> _text(Stream<List<int>> stream) =>
      stream.transform(const Utf8Decoder(allowMalformed: true)).join();

  @override
  Future<String?> selectRegion(RegionColors colors) async {
    _cancelled = false;
    final process = await _start(slurp, [
      '-b',
      _hex(colors.cover),
      '-s',
      '#00000000',
      '-c',
      _hex(colors.border),
      '-w',
      '2',
      '-f',
      '%x,%y %wx%h',
    ]);
    _selection = process;
    if (_cancelled) _end(process);
    try {
      final (output, error, code) = await (
        _text(process.stdout),
        _text(process.stderr),
        process.exitCode,
      ).wait;
      if (_cancelled) return null;
      if (code != 0) {
        if (error.contains('selection cancelled')) return null;
        throw const CaptureException(CaptureProblem.screen);
      }
      return draggedArea(output);
    } finally {
      if (_selection == process) _selection = null;
    }
  }

  @override
  void cancelSelection() {
    _cancelled = true;
    if (_selection case final process?) _end(process);
  }

  @override
  Future<void> shoot(ScreenPart part, File file) async {
    final process = await _start(grim, [
      '-t',
      'png',
      if (part.monitor case final name?) ...['-o', name],
      if (part.area case final area?) ...['-g', area],
      file.path,
    ]);
    final timer = Timer(patience, () => _end(process));
    final String error;
    final int code;
    try {
      (_, error, code) = await (
        _text(process.stdout),
        _text(process.stderr),
        process.exitCode,
      ).wait;
    } finally {
      timer.cancel();
    }
    var complete = false;
    try {
      complete = code == 0 && await completePng(file);
    } on FileSystemException {
      throw const CaptureException(CaptureProblem.write);
    }
    if (complete) return;
    if (error.contains('No space left') || await storageFull(file)) {
      throw const CaptureException(CaptureProblem.full);
    }
    // It ended well and still left no picture: the writing went wrong.
    throw CaptureException(
      code == 0 ? CaptureProblem.write : CaptureProblem.screen,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    for (final process in _running.toList()) {
      _end(process);
    }
  }
}
