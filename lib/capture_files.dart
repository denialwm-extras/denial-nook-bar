// SPDX-License-Identifier: GPL-3.0-only
/// Where captures are saved: folders, names, and files that never replace
/// another one.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:denial_flutter_sdk/applications.dart' show RuntimePaths;

import 'banner_picker.dart' show userDirectory;

/// What went wrong, in the words the user sees.
enum CaptureProblem {
  folder('Folder unavailable', 'It is missing or cannot be written to.'),
  full('Storage is full', 'Free some space or choose another folder.'),
  write('Could not save screenshot', 'Choose another folder and try again.'),
  panel('Could not take screenshot', 'The sidebar did not leave the screen.'),
  screen('Could not take screenshot', 'The screen could not be read.'),
  missing('Screenshots unavailable', 'Install grim, and slurp for regions.'),

  recorderMissing(
    'Screen recording unavailable',
    'Install gpu-screen-recorder, and slurp for regions.',
  ),
  recorderSignals(
    'Could not start recording',
    'Stop would not work on this system. It needs env from GNU coreutils.',
  ),
  recorderPanel(
    'Could not start recording',
    'The sidebar did not leave the screen.',
    'Try again',
  ),
  recorderChip(
    'Could not start recording',
    'The Stop control could not be shown.',
    'Try again',
  ),
  recorderStart(
    'Could not start recording',
    'The screen could not be recorded.',
    'Try again',
  ),
  recorderDenied(
    'Screen permission denied',
    'Try again using the system permission dialog.',
    'Try again',
  ),
  display(
    'Display unavailable',
    'Choose another display to record.',
    'Choose display',
  ),
  oneDisplay(
    'Could not record region',
    'Select an area on a single display.',
    'Try again',
  ),
  source(
    'Audio source unavailable',
    'Choose a source before recording.',
    'Choose source',
  ),
  microphoneLost(
    'Microphone disconnected',
    'Recording stopped. Choose a source before restarting.',
    'Choose source',
  ),
  systemLost(
    'System audio source disconnected',
    'Recording stopped. Choose a source before restarting.',
    'Choose source',
  ),
  recordingFull('Storage is full', 'Recording stopped. Choose another folder.'),
  displayLost('Recording stopped', 'No display was left for the Stop control.'),
  recorderEnded('Recording stopped', 'The recorder ended by itself.'),
  unfinished('Could not finish recording', 'The file was not completed.');

  const CaptureProblem(this.title, this.detail, [this._action]);
  final String title;
  final String detail;
  final String? _action;

  /// Whether another folder may help.
  bool get aboutFolder =>
      this == folder || this == full || this == write || this == recordingFull;

  /// What a notification offers to do about it.
  String? get action => aboutFolder ? 'Choose folder' : _action;
  bool get retry => _action == 'Try again';
}

class CaptureException implements Exception {
  const CaptureException(this.problem);
  final CaptureProblem problem;
  @override
  String toString() => 'CaptureException(${problem.name})';
}

/// Out of space, or over the user's quota.
bool _full(FileSystemException e) =>
    e.osError?.errorCode == 28 || e.osError?.errorCode == 122;

CaptureProblem _writeProblem(FileSystemException e) =>
    _full(e) ? CaptureProblem.full : CaptureProblem.write;

/// Pictures/Screenshots, wherever this system keeps pictures.
Future<String> defaultScreenshotFolder(RuntimePaths paths) =>
    _systemFolder(paths, 'PICTURES', 'Pictures', 'Screenshots');

/// Videos/Recordings, wherever this system keeps videos.
Future<String> defaultRecordingFolder(RuntimePaths paths) =>
    _systemFolder(paths, 'VIDEOS', 'Videos', 'Recordings');

Future<String> _systemFolder(
  RuntimePaths paths,
  String key,
  String usual,
  String own,
) async {
  var userDirs = '';
  try {
    userDirs = await File('${paths.configHome}/user-dirs.dirs').readAsString();
  } on Object {
    // The usual folder is used instead.
  }
  return '${userDirectory(paths, userDirs, key, usual)}/$own';
}

bool _plainPath(String path) =>
    path.startsWith('/') && !path.contains('\u0000');

var _count = 0;

/// A hidden, empty file of our own in [folder]. That it could be made proves
/// that the folder can be written to. With [create] a missing folder is made.
Future<File> reserveTemporary(String folder, {bool create = false}) async {
  if (!_plainPath(folder)) throw const CaptureException(CaptureProblem.folder);
  try {
    if (create) await Directory(folder).create(recursive: true);
    if (!await Directory(folder).exists()) {
      throw const CaptureException(CaptureProblem.folder);
    }
    final file = File('$folder/.licorice-nook-bar-$pid-${_count++}.part');
    return await file.create(exclusive: true);
  } on FileSystemException catch (e) {
    throw CaptureException(
      _full(e) ? CaptureProblem.full : CaptureProblem.folder,
    );
  }
}

/// Whether [folder] is there and can be written to.
Future<bool> folderWorks(String folder) async {
  try {
    final file = await reserveTemporary(folder);
    await discard(file);
    return true;
  } on CaptureException catch (e) {
    // A full disk does not make the choice wrong.
    return e.problem == CaptureProblem.full;
  }
}

Future<void> discard(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // Already gone.
  }
}

/// Whether one more megabyte does not fit beside [file].
Future<bool> storageFull(File file) async {
  RandomAccessFile? open;
  try {
    open = await file.open(mode: FileMode.append);
    await open.writeFrom(Uint8List(1024 * 1024));
    await open.flush();
    return false;
  } on FileSystemException catch (e) {
    return _full(e);
  } finally {
    try {
      await open?.close();
    } on FileSystemException {
      // The write already said what is wrong.
    }
  }
}

/// Whether [file] starts and ends as a PNG does. One that was cut short has no
/// end.
Future<bool> completePng(File file) async {
  const head = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  const tail = [0, 0, 0, 0, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82];
  bool same(List<int> a, List<int> b) =>
      a.length == b.length && a.indexed.every((v) => b[v.$1] == v.$2);
  final open = await file.open();
  try {
    final length = await open.length();
    if (length < head.length + tail.length) return false;
    final start = await open.read(head.length);
    await open.setPosition(length - tail.length);
    return same(start, head) && same(await open.read(tail.length), tail);
  } finally {
    await open.close();
  }
}

String captureName(DateTime time) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}'
      '_${two(time.hour)}-${two(time.minute)}-${two(time.second)}';
}

/// A new, empty file, whose name was not in use.
Future<File> _take(String folder, String stem, String extension) async {
  for (var i = 1; ; i++) {
    final name = i == 1 ? stem : '$stem-$i';
    try {
      return await File('$folder/$name.$extension').create(exclusive: true);
    } on PathExistsException {
      if (i == 999) rethrow;
    }
  }
}

Future<void> _flush(File file) async {
  final open = await file.open(mode: FileMode.append);
  try {
    await open.flush();
  } finally {
    await open.close();
  }
}

/// Gives [file] its final name once it is safely on the disk. The name is
/// taken first, so nothing that is already there can be replaced.
Future<String> publish(
  File file, {
  required String stem,
  required String extension,
}) async {
  File? taken;
  try {
    await _flush(file);
    taken = await _take(file.parent.path, stem, extension);
    await file.rename(taken.path);
    return taken.path;
  } on FileSystemException catch (e) {
    if (taken != null) await discard(taken);
    throw CaptureException(_writeProblem(e));
  }
}

/// The file of a recording has its final name from the start: if the shell
/// goes away, the recorder still finishes a file that can be found.
Future<File> reserveRecording(String folder, String stem) async {
  try {
    return await _take(folder, stem, 'mp4');
  } on FileSystemException catch (e) {
    throw CaptureException(
      _full(e) ? CaptureProblem.full : CaptureProblem.folder,
    );
  }
}

Future<int> sizeOf(File file) async {
  try {
    return await file.length();
  } on FileSystemException {
    return 0;
  }
}

/// Whether [file] is an MP4 that was finished, and is safely on the disk. Its
/// parts have to fill it exactly, with an index and a picture among them.
Future<bool> completeMp4(File file) async {
  RandomAccessFile? open;
  try {
    await _flush(file);
    open = await file.open();
    final length = await open.length();
    final seen = <String>{};
    var at = 0;
    while (at < length) {
      if (length - at < 8) return false;
      await open.setPosition(at);
      final bytes = await open.read(16);
      final head = ByteData.sublistView(bytes);
      final name = String.fromCharCodes(bytes, 4, 8);
      var size = head.getUint32(0);
      if (size == 1 && head.lengthInBytes == 16) size = head.getUint64(8);
      if (size < 8 || size > length - at) return false;
      if (at == 0 && name != 'ftyp') return false;
      if (size > 8) seen.add(name);
      at += size;
    }
    return seen.containsAll(const ['ftyp', 'moov', 'mdat']);
  } on FileSystemException {
    return false;
  } finally {
    try {
      await open?.close();
    } on FileSystemException {
      // It was only read.
    }
  }
}
