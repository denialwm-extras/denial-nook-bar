// SPDX-License-Identifier: GPL-3.0-only
/// What a banner file is, how it is placed and the frame kept of a video.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'banner_video.dart';

enum BannerKind { picture, gif, webp, video }

enum BannerFit { fill, fit, stretch }

/// A file and how it is placed.
class BannerChoice {
  const BannerChoice({
    this.path = '',
    this.fit = BannerFit.fill,
    this.x = 0.5,
    this.y = 0.5,
    this.play = true,
    this.frame = '',
  });

  /// [style] is what [encode] made. It counts only for the file it was made
  /// for, because the path can also be typed in Denial Settings.
  factory BannerChoice.decode(String path, String style) {
    try {
      final v = jsonDecode(style) as Map;
      if (v['path'] != path) return BannerChoice(path: path);
      double fraction(Object? n) =>
          n is num && n.isFinite ? n.toDouble().clamp(0.0, 1.0) : 0.5;
      return BannerChoice(
        path: path,
        fit:
            BannerFit.values.where((f) => f.name == v['fit']).firstOrNull ??
            BannerFit.fill,
        x: fraction(v['x']),
        y: fraction(v['y']),
        play: v['play'] != false,
        frame: v['frame'] is String ? v['frame'] as String : '',
      );
    } on Object {
      return BannerChoice(path: path);
    }
  }

  /// Empty for no banner.
  final String path;
  final BannerFit fit;

  /// The part that shows when [fit] crops: 0 is the left or the top.
  final double x, y;
  final bool play;

  /// The saved first frame of a video, or empty.
  final String frame;

  BoxFit get boxFit => switch (fit) {
    BannerFit.fill => BoxFit.cover,
    BannerFit.fit => BoxFit.contain,
    BannerFit.stretch => BoxFit.fill,
  };
  Alignment get alignment => fit == BannerFit.fill
      ? Alignment(2 * x - 1, 2 * y - 1)
      : Alignment.center;

  BannerChoice copy({
    BannerFit? fit,
    double? x,
    double? y,
    bool? play,
    String? frame,
  }) => BannerChoice(
    path: path,
    fit: fit ?? this.fit,
    x: x ?? this.x,
    y: y ?? this.y,
    play: play ?? this.play,
    frame: frame ?? this.frame,
  );

  String encode() => path.isEmpty
      ? ''
      : jsonEncode({
          'path': path,
          'fit': fit.name,
          'x': x,
          'y': y,
          'play': play,
          'frame': frame,
        });
}

/// What the file says it is, whatever its name says. Null for no picture that
/// Flutter reads, which leaves video.
BannerKind? pictureKind(Uint8List head) {
  bool has(int at, List<int> bytes) =>
      head.length >= at + bytes.length &&
      bytes.indexed.every((b) => head[at + b.$1] == b.$2);
  if (has(0, 'GIF8'.codeUnits)) return BannerKind.gif;
  if (has(0, 'RIFF'.codeUnits) && has(8, 'WEBP'.codeUnits)) {
    return BannerKind.webp;
  }
  if (has(0, const [0x89, 0x50, 0x4e, 0x47]) ||
      has(0, const [0xff, 0xd8, 0xff]) ||
      has(0, 'BM'.codeUnits)) {
    return BannerKind.picture;
  }
  return null;
}

/// A still picture in the container of a video. Flutter cannot read it, and
/// ffmpeg would show it as a video of one frame.
bool _stillContainer(Uint8List head) =>
    head.length >= 12 &&
    ascii.decode(head.sublist(4, 8), allowInvalid: true) == 'ftyp' &&
    const {
      'avif',
      'avis',
      'heic',
      'heix',
      'mif1',
      'msf1',
    }.contains(ascii.decode(head.sublist(8, 12), allowInvalid: true));

/// Reads only the first bytes. Throws a [BannerException].
Future<BannerKind> bannerKind(String path) async {
  await requireFile(path);
  final Uint8List head;
  try {
    final file = await File(path).open();
    try {
      head = await file.read(16);
    } finally {
      await file.close();
    }
  } on FileSystemException {
    throw const BannerException(BannerProblem.broken);
  }
  if (head.length < 12 || _stillContainer(head)) {
    throw const BannerException(BannerProblem.broken);
  }
  return pictureKind(head) ?? BannerKind.video;
}

/// Every frame of an animation is read at its full size, whatever size is asked
/// for. One of more pixels than this shows only its first frame.
const animationPixels = 1920 * 1080;
bool tooLargeToAnimate(int width, int height) =>
    width * height > animationPixels;

/// Larger than any screen or camera needs, and not worth the memory to try.
const _pictureSide = 16384, _picturePixels = 200 * 1000 * 1000;

Future<ui.ImageDescriptor> _describe(ui.ImmutableBuffer buffer) async {
  final picture = await ui.ImageDescriptor.encoded(buffer);
  if (picture.width > _pictureSide ||
      picture.height > _pictureSide ||
      picture.width * picture.height > _picturePixels) {
    picture.dispose();
    throw const BannerException(BannerProblem.broken);
  }
  return picture;
}

/// What the page must know of a file before it shows it.
class BannerFile {
  const BannerFile(this.kind, {this.still = false});
  final BannerKind kind;

  /// A GIF or WebP that is too large to animate. It may have one frame only,
  /// which looks the same.
  final bool still;
}

Future<BannerFile> readBannerFile(String path) async {
  final kind = await bannerKind(path);
  if (kind == BannerKind.video) return BannerFile(kind);
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? picture;
  try {
    buffer = await ui.ImmutableBuffer.fromFilePath(path);
    picture = await _describe(buffer);
    return BannerFile(
      kind,
      still:
          kind != BannerKind.picture &&
          tooLargeToAnimate(picture.width, picture.height),
    );
  } on Object {
    throw const BannerException(BannerProblem.broken);
  } finally {
    picture?.dispose();
    buffer?.dispose();
  }
}

final bannerFileProvider = FutureProvider.autoDispose
    .family<BannerFile, String>(
      (ref, path) => readBannerFile(path),
      retry: _never,
    );

/// The first frame of [picture] at the size that covers [box]. No other frame
/// is read, and nothing of the full size is kept.
Future<({ui.Image image, int frames})> _firstFrame(
  ui.ImageDescriptor picture,
  Size box,
) async {
  final size = FrameSize.cover(
    picture.width,
    picture.height,
    box.width,
    box.height,
  );
  final codec = await picture.instantiateCodec(
    targetWidth: size.width,
    targetHeight: size.height,
  );
  final ui.Image full;
  final int frames;
  try {
    frames = codec.frameCount;
    full = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  if (full.width <= size.width && full.height <= size.height) {
    return (image: full, frames: frames);
  }
  // An animation ignores the size that was asked for.
  final recorder = ui.PictureRecorder();
  final area = Size(size.width.toDouble(), size.height.toDouble());
  Canvas(recorder).drawImageRect(
    full,
    Offset.zero & Size(full.width.toDouble(), full.height.toDouble()),
    Offset.zero & area,
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  try {
    return (
      image: await drawing.toImage(size.width, size.height),
      frames: frames,
    );
  } finally {
    drawing.dispose();
    full.dispose();
  }
}

/// Only the first frame of a file, no larger than needed to cover [box].
@immutable
class FirstFrameImage extends ImageProvider<FirstFrameImage> {
  const FirstFrameImage(this.path, this.box);
  final String path;

  /// In pixels of the monitor.
  final Size box;

  @override
  Future<FirstFrameImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    FirstFrameImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_read());

  Future<ImageInfo> _read() async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? picture;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
      picture = await _describe(buffer);
      return ImageInfo(image: (await _firstFrame(picture, box)).image);
    } on Object {
      // The file may be right the next time.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    } finally {
      picture?.dispose();
      buffer?.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is FirstFrameImage && other.path == path && other.box == box;
  @override
  int get hashCode => Object.hash(path, box);
}

final bannerDecoderProvider = Provider<BannerDecoder Function()>(
  (_) => FfmpegDecoder.new,
);

/// Whether this system can play a video at all.
final videoAvailableProvider = FutureProvider.autoDispose<bool>(
  (_) => FfmpegDecoder.available(),
);

Duration? _never(int count, Object error) => null;

/// A file in the picker, with a small still picture of it.
class BannerAsset {
  const BannerAsset({
    required this.path,
    required this.kind,
    required this.width,
    required this.height,
    required this.still,
    this.duration = Duration.zero,
  });
  final String path;
  final BannerKind kind;
  final int width, height;
  final ui.Image still;
  final Duration duration;

  bool get moves => kind != BannerKind.picture;

  /// Whether it is an animation that shows only its first frame.
  bool get tooLarge =>
      moves && kind != BannerKind.video && tooLargeToAnimate(width, height);
  String get length {
    final s = duration.inSeconds;
    final h = s ~/ 3600, m = s ~/ 60 % 60;
    String two(int n) => '$n'.padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s % 60)}' : '$m:${two(s % 60)}';
  }

  String get badge => switch (kind) {
    BannerKind.picture => '',
    BannerKind.gif => 'GIF',
    BannerKind.webp => 'WebP',
    BannerKind.video => length,
  };
  String get spoken => switch (kind) {
    BannerKind.picture => 'picture',
    BannerKind.gif => 'animated GIF',
    BannerKind.webp => 'animated WebP',
    BannerKind.video => 'video, ${duration.inSeconds} seconds',
  };
  String get detail => switch (kind) {
    BannerKind.picture => 'Picture, $width x $height',
    BannerKind.video => 'Video, $width x $height, $length',
    _ => '$badge, $width x $height',
  };
}

/// Two files at a time. A folder of videos would otherwise start as many
/// processes as there are tiles.
class _Gate {
  int free = 2;
  final waiting = Queue<Completer<void>>();
  Future<void> enter() {
    if (free > 0) {
      free--;
      return Future.value();
    }
    final turn = Completer<void>();
    waiting.add(turn);
    return turn.future;
  }

  void leave() => waiting.isEmpty ? free++ : waiting.removeFirst().complete();
}

final _gateProvider = Provider((_) => _Gate());

/// The tiles are 184 x 76 at most; this is enough for a scale of 2.
const _tileWidth = 368.0, _tileHeight = 152.0;

final bannerAssetProvider = FutureProvider.autoDispose
    .family<BannerAsset, String>((ref, path) async {
      final decoder = ref.watch(bannerDecoderProvider)();
      var gone = false;
      BannerAsset? asset;
      ref.onDispose(() {
        gone = true;
        decoder.close();
        asset?.still.dispose();
      });
      final gate = ref.watch(_gateProvider);
      await gate.enter();
      try {
        // Scrolled away before its turn.
        if (gone) throw const BannerException(BannerProblem.unavailable);
        final result = await inspectBanner(path, decoder);
        if (gone) {
          result.still.dispose();
          throw const BannerException(BannerProblem.unavailable);
        }
        return asset = result;
      } finally {
        gate.leave();
      }
    }, retry: _never);

Future<BannerAsset> inspectBanner(String path, BannerDecoder decoder) async {
  final kind = await bannerKind(path);
  if (kind == BannerKind.video) {
    final info = await decoder.probe(path);
    final size = FrameSize.cover(
      info.width,
      info.height,
      _tileWidth,
      _tileHeight,
    );
    return BannerAsset(
      path: path,
      kind: kind,
      width: info.width,
      height: info.height,
      duration: info.duration,
      still: await rgbaImage(await decoder.frame(path, size), size),
    );
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? picture;
  try {
    buffer = await ui.ImmutableBuffer.fromFilePath(path);
    picture = await _describe(buffer);
    final (:image, :frames) = await _firstFrame(
      picture,
      const Size(_tileWidth, _tileHeight),
    );
    return BannerAsset(
      path: path,
      kind: frames > 1 ? kind : BannerKind.picture,
      width: picture.width,
      height: picture.height,
      still: image,
    );
  } on Object {
    throw const BannerException(BannerProblem.broken);
  } finally {
    picture?.dispose();
    buffer?.dispose();
  }
}

Future<ui.Image> rgbaImage(Uint8List pixels, FrameSize size) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  ui.ImageDescriptor? raw;
  ui.Codec? codec;
  try {
    raw = ui.ImageDescriptor.raw(
      buffer,
      width: size.width,
      height: size.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    codec = await raw.instantiateCodec();
    return (await codec.getNextFrame()).image;
  } finally {
    codec?.dispose();
    raw?.dispose();
    buffer.dispose();
  }
}

/// Whether the panel is fully in. Nothing moves while it slides.
class BannerActivity extends InheritedWidget {
  const BannerActivity({super.key, required this.active, required super.child});
  final bool active;
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BannerActivity>()?.active ??
      true;
  @override
  bool updateShouldNotify(BannerActivity old) => active != old.active;
}

Directory _frames(String cacheHome, [String name = 'licorice_nook_bar']) =>
    Directory('$cacheHome/denial/$name/banner');

Future<String> saveBannerFrame(String cacheHome, ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw const BannerException(BannerProblem.broken);
  final folder = await _frames(cacheHome).create(recursive: true);
  // A new name each time, because Flutter keeps pictures by their path.
  final path =
      '${folder.path}/frame-${DateTime.now().microsecondsSinceEpoch}.png';
  await File(path).writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
  return path;
}

/// Deletes the frames this plugin saved, except [keep]. Other files in that
/// folder are never touched.
Future<void> removeBannerFrames(String cacheHome, {String keep = ''}) async {
  // The second is from before Licorice Plugins. A banner chosen then still
  // uses the frame there.
  for (final name in const ['licorice_nook_bar', 'denial_sidebar']) {
    try {
      final files = _frames(cacheHome, name).list(followLinks: false);
      await for (final file in files) {
        if (file is File &&
            file.path != keep &&
            RegExp(r'/frame-\d+\.png$').hasMatch(file.path)) {
          await file.delete();
        }
      }
    } on FileSystemException {
      // There is none, or it goes with the next change.
    }
  }
}
