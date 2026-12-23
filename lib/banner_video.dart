// SPDX-License-Identifier: GPL-3.0-only
/// Video frames for the banner. ffmpeg reads the file in a process of its own,
/// so a broken video can never take the shell down.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Only containers that hold their own video. Playlists, streams and lists of
/// files are left out, so no file can point ffmpeg at the network.
const _formats = 'mov,matroska,webm,avi,mpeg,mpegts,mpegvideo,ogg,flv,asf';
const _input = [
  '-protocol_whitelist',
  'file,pipe',
  '-format_whitelist',
  _formats,
];

/// Portrait videos cover the banner with many hidden rows. This bounds them.
const _maximumPixels = 640 * 1000;

enum BannerProblem {
  missing('Banner not found'),
  broken("Can't open banner"),
  unavailable('Video unavailable');

  const BannerProblem(this.label);
  final String label;
}

class BannerException implements Exception {
  const BannerException(this.problem);
  final BannerProblem problem;
  @override
  String toString() => problem.label;
}

class VideoInfo {
  const VideoInfo(this.width, this.height, this.duration);

  /// As shown: turned and with square pixels.
  final int width, height;
  final Duration duration;
}

class FrameSize {
  const FrameSize(this.width, this.height);

  /// The least size that covers [boxWidth] x [boxHeight] in the original
  /// proportion. Never larger than the original.
  factory FrameSize.cover(
    int width,
    int height,
    double boxWidth,
    double boxHeight,
  ) {
    var factor = min(1.0, max(boxWidth / width, boxHeight / height));
    final pixels = width * height * factor * factor;
    if (pixels > _maximumPixels) factor *= sqrt(_maximumPixels / pixels);
    return FrameSize(
      max(1, (width * factor).round()),
      max(1, (height * factor).round()),
    );
  }
  final int width, height;
  int get bytes => width * height * 4;
  @override
  bool operator ==(Object other) =>
      other is FrameSize && other.width == width && other.height == height;
  @override
  int get hashCode => Object.hash(width, height);
}

/// One use of a video. [close] ends everything it started, also what is still
/// starting. Methods throw a [BannerException].
abstract interface class BannerDecoder {
  Future<VideoInfo> probe(String path);

  /// The first frame, as RGBA.
  Future<Uint8List> frame(String path, FrameSize size);

  /// Loops without sound until [close]. The next frame is given only after
  /// [onFrame] is done, and those in between are dropped. The bytes are reused
  /// after that. [onFailed] is called at most once, and not after [close].
  void play(
    String path,
    FrameSize size, {
    required Future<void> Function(Uint8List pixels) onFrame,
    required void Function() onFailed,
  });
  void close();
}

/// Throws unless [path] is a plain file of this computer.
Future<void> requireFile(String path) async {
  if (!path.startsWith('/') || path.contains('\u0000')) {
    throw const BannerException(BannerProblem.missing);
  }
  if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
    throw const BannerException(BannerProblem.missing);
  }
}

class FfmpegDecoder implements BannerDecoder {
  FfmpegDecoder({
    this.ffmpeg = '/usr/bin/ffmpeg',
    this.ffprobe = '/usr/bin/ffprobe',
    this.patience = const Duration(seconds: 10),
  });
  final String ffmpeg, ffprobe;

  /// How long ffmpeg may stay silent.
  final Duration patience;
  final _running = <Process>{};
  bool _closed = false;

  /// Frames received and frames dropped because the last was still in use.
  int received = 0, dropped = 0;
  List<int> get pids => [for (final p in _running) p.pid];

  static Future<bool> available() async =>
      await File('/usr/bin/ffmpeg').exists() &&
      await File('/usr/bin/ffprobe').exists();

  Future<Process> _start(String program, List<String> arguments) async {
    if (_closed) throw const BannerException(BannerProblem.unavailable);
    final Process process;
    try {
      process = await Process.start(program, arguments);
    } on ProcessException {
      throw const BannerException(BannerProblem.unavailable);
    }
    if (_closed) {
      process.kill(ProcessSignal.sigkill);
      throw const BannerException(BannerProblem.unavailable);
    }
    _running.add(process);
    unawaited(process.exitCode.whenComplete(() => _running.remove(process)));
    // Read and forgotten: a full pipe would stop ffmpeg.
    process.stderr.listen((_) {});
    return process;
  }

  /// What [program] writes, which must be at most [limit] bytes.
  Future<Uint8List> _output(
    String program,
    List<String> arguments,
    int limit,
  ) async {
    final process = await _start(program, arguments);
    final timer = Timer(patience, () => process.kill(ProcessSignal.sigkill));
    try {
      final result = BytesBuilder(copy: false);
      await for (final chunk in process.stdout) {
        result.add(chunk);
        if (result.length > limit) break;
      }
      if (result.length > limit) process.kill(ProcessSignal.sigkill);
      if (await process.exitCode != 0 || result.length > limit) {
        throw const BannerException(BannerProblem.broken);
      }
      return result.takeBytes();
    } finally {
      timer.cancel();
    }
  }

  @override
  Future<VideoInfo> probe(String path) async {
    await requireFile(path);
    final reply = await _output(ffprobe, [
      '-v',
      'error',
      ..._input,
      '-select_streams',
      'v:0',
      '-show_entries',
      'stream=width,height,sample_aspect_ratio:stream_side_data=rotation'
          ':format=duration',
      '-of',
      'json',
      path,
    ], 64 * 1024);
    try {
      return parseProbe(utf8.decode(reply));
    } on Object {
      throw const BannerException(BannerProblem.broken);
    }
  }

  @override
  Future<Uint8List> frame(String path, FrameSize size) async {
    await requireFile(path);
    final pixels = await _output(ffmpeg, [
      ..._arguments(path, size),
      '-frames:v',
      '1',
      'pipe:1',
    ], size.bytes);
    if (pixels.length != size.bytes) {
      throw const BannerException(BannerProblem.broken);
    }
    return pixels;
  }

  static List<String> _arguments(
    String path,
    FrameSize size, {
    bool loop = false,
  }) => [
    '-nostdin',
    '-v',
    'error',
    '-threads',
    '2',
    '-filter_threads',
    '1',
    ..._input,
    if (loop) ...['-re', '-stream_loop', '-1'],
    '-i',
    path,
    '-map',
    '0:v:0',
    '-an',
    '-sn',
    '-dn',
    '-vf',
    // Drops what is above 30 a second before the work of making it smaller,
    // and never makes up frames for a slower video.
    r"fps=fps='if(between(source_fps,1,30),source_fps,30)',"
        'scale=${size.width}:${size.height}:flags=bilinear,setsar=1',
    '-pix_fmt',
    'rgba',
    '-f',
    'rawvideo',
  ];

  @override
  void play(
    String path,
    FrameSize size, {
    required Future<void> Function(Uint8List pixels) onFrame,
    required void Function() onFailed,
  }) {
    unawaited(_play(path, size, onFrame, onFailed));
  }

  Future<void> _play(
    String path,
    FrameSize size,
    Future<void> Function(Uint8List) onFrame,
    void Function() onFailed,
  ) async {
    var failed = false;
    Process? process;
    Timer? watch;
    void fail() {
      watch?.cancel();
      process?.kill(ProcessSignal.sigkill);
      if (failed || _closed) return;
      failed = true;
      onFailed();
    }

    try {
      await requireFile(path);
      process = await _start(ffmpeg, [
        ..._arguments(path, size, loop: true),
        'pipe:1',
      ]);
    } on BannerException {
      return fail();
    }
    var seen = received;
    watch = Timer.periodic(patience, (_) {
      if (seen == received) fail();
      seen = received;
    });
    // One frame is being put together while the other is in use.
    var next = Uint8List(size.bytes), shown = Uint8List(size.bytes);
    var filled = 0;
    var busy = false;
    process.stdout.listen(
      (chunk) {
        if (_closed || failed) return;
        var from = 0;
        while (from < chunk.length) {
          final count = min(next.length - filled, chunk.length - from);
          next.setRange(filled, filled + count, chunk, from);
          filled += count;
          from += count;
          if (filled < next.length) return;
          filled = 0;
          received++;
          if (busy) {
            dropped++;
            continue;
          }
          busy = true;
          (next, shown) = (shown, next);
          unawaited(
            Future.sync(() => onFrame(shown))
                .then((_) => busy = false, onError: (Object _) => fail()),
          );
        }
      },
      // It loops for ever, so an end is a failure unless it was asked for.
      onDone: fail,
      onError: (Object _) => fail(),
      cancelOnError: true,
    );
  }

  @override
  void close() {
    _closed = true;
    for (final process in _running) {
      process.kill(ProcessSignal.sigkill);
    }
  }
}

VideoInfo parseProbe(String text) {
  final data = jsonDecode(text) as Map;
  final stream = (data['streams'] as List).first as Map;
  var width = (stream['width'] as num).toInt();
  var height = (stream['height'] as num).toInt();
  if (width <= 0 || height <= 0 || width > 16384 || height > 16384) {
    throw const FormatException('Size');
  }
  final aspect = '${stream['sample_aspect_ratio']}'.split(':');
  if (aspect.length == 2) {
    final x = double.tryParse(aspect[0]) ?? 0, y = double.tryParse(aspect[1]);
    if (x > 0 && y != null && y > 0 && x / y > 0.1 && x / y < 10) {
      width = (width * x / y).round();
    }
  }
  final turn = [
    for (final side in (stream['side_data_list'] as List?) ?? const [])
      if (side is Map && side['rotation'] is num) side['rotation'] as num,
  ].firstOrNull;
  if (turn != null && turn.abs().round() % 180 == 90) {
    (width, height) = (height, width);
  }
  final seconds =
      double.tryParse('${(data['format'] as Map?)?['duration']}') ?? 0;
  return VideoInfo(
    max(1, width),
    height,
    Duration(
      milliseconds: seconds.isFinite && seconds > 0 && seconds < 1e9
          ? (seconds * 1000).round()
          : 0,
    ),
  );
}
