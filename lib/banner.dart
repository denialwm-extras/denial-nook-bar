// SPDX-License-Identifier: GPL-3.0-only
/// The banner: a picture, an animation or a video of the user's, else the
/// wallpaper, else a color.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_media.dart';
import 'banner_video.dart';

/// The banner's size on the page. A picture is read for the taller of its two
/// heights, so that a page that changes its height does not read it again.
const bannerWidth = 430.0, bannerTall = 84.0, bannerShort = 48.0;

/// Whether an animation may run here and now.
bool bannerMoves(BuildContext context, {required bool play}) =>
    play &&
    BannerActivity.of(context) &&
    TickerMode.valuesOf(context).enabled &&
    !liquidMotionReducedOf(context);

class BannerImage extends ConsumerStatefulWidget {
  const BannerImage({
    super.key,
    required this.choice,
    this.fallback,
    this.onProblem,
  });
  final BannerChoice choice;
  final WallpaperResource? fallback;

  /// Null when the banner is fine again. Never called during a build.
  final ValueChanged<BannerProblem?>? onProblem;
  @override
  ConsumerState<BannerImage> createState() => _BannerImageState();
}

class _BannerImageState extends ConsumerState<BannerImage> {
  BannerProblem? problem;

  /// What a video or a picture found out after its file was opened.
  BannerProblem? failure;

  /// A saved frame that cannot be read.
  String? frameGone;

  @override
  void didUpdateWidget(BannerImage old) {
    super.didUpdateWidget(old);
    if (old.choice.path != widget.choice.path) failure = null;
  }

  void report(BannerProblem? value) {
    if (value == problem) return;
    problem = value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onProblem?.call(problem);
    });
  }

  /// Called by a picture while it is built and by a video at any time.
  void failed(String path, BannerProblem value) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && path == widget.choice.path && failure != value) {
          setState(() => failure = value);
        }
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final choice = widget.choice;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final pixels =
            Size(
              bounds.maxWidth,
              bounds.maxHeight < bannerTall ? bannerTall : bounds.maxHeight,
            ) *
            dpr;
        final empty = ColoredBox(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: const SizedBox.expand(),
        );
        final fallback = widget.fallback;
        final standard = fallback == null
            ? empty
            : bannerPicture(
                wallpaperImageProvider(
                  fallback,
                  targetPixelSize: bounds.biggest * dpr,
                ),
                otherwise: (_) => empty,
              );
        final path = choice.path;
        if (path.isEmpty) {
          report(null);
          return standard;
        }
        final file = ref.watch(bannerFileProvider(path));
        final found = switch (file.error) {
          null => failure,
          BannerException(:final problem) => problem,
          _ => BannerProblem.broken,
        };
        report(found);
        if (found == BannerProblem.missing || found == BannerProblem.broken) {
          return standard;
        }
        // A moment only, and a picture shows nothing until it is read either.
        final read = file.value;
        if (read == null) return const SizedBox.expand();
        final space = choice.fit == BannerFit.fit ? empty : null;
        if (read.kind != BannerKind.video) {
          return Stack(
            fit: StackFit.expand,
            children: [
              ?space,
              TickerMode(
                enabled: bannerMoves(context, play: choice.play),
                child: bannerPicture(
                  read.still
                      ? FirstFrameImage(path, pixels)
                      : wallpaperImageProvider(
                          WallpaperResource.file(path),
                          targetPixelSize: pixels,
                        ),
                  choice: choice,
                  otherwise: (_) {
                    failed(path, BannerProblem.broken);
                    return standard;
                  },
                ),
              ),
            ],
          );
        }
        Widget saved(Widget otherwise) => choice.frame.isEmpty
            ? otherwise
            : bannerPicture(
                FileImage(File(choice.frame)),
                choice: choice,
                otherwise: (_) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && frameGone != choice.frame) {
                      setState(() => frameGone = choice.frame);
                    }
                  });
                  return otherwise;
                },
              );
        if (found == BannerProblem.unavailable) {
          return Stack(
            fit: StackFit.expand,
            children: [?space, saved(standard)],
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ?space,
            VideoFrames(
              key: ValueKey(path),
              path: path,
              play: choice.play,
              pixels: pixels,
              still: choice.frame.isEmpty || frameGone == choice.frame,
              onFailed: (problem) => failed(path, problem),
              builder: (context, frames) => VideoPicture(
                frames: frames,
                choice: choice,
                otherwise: saved(empty),
              ),
            ),
          ],
        );
      },
    );
  }
}

Widget bannerPicture(
  ImageProvider provider, {
  BannerChoice choice = const BannerChoice(),
  required Widget Function(Object error) otherwise,
}) => Image(
  image: provider,
  width: double.infinity,
  height: double.infinity,
  fit: choice.boxFit,
  alignment: choice.alignment,
  gaplessPlayback: true,
  excludeFromSemantics: true,
  errorBuilder: (_, error, _) => otherwise(error),
);

/// The newest frame of [frames], placed as [choice] says.
class VideoPicture extends StatelessWidget {
  const VideoPicture({
    super.key,
    required this.frames,
    required this.choice,
    required this.otherwise,
  });
  final ValueListenable<ui.Image?> frames;
  final BannerChoice choice;

  /// Until there is a frame.
  final Widget otherwise;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: frames,
    builder: (context, frame, waiting) => frame == null
        ? waiting!
        : RawImage(
            image: frame,
            width: double.infinity,
            height: double.infinity,
            fit: choice.boxFit,
            alignment: choice.alignment,
            filterQuality: FilterQuality.medium,
          ),
    child: otherwise,
  );
}

/// Reads a video while it may move here, and ends the reading process as soon
/// as it may not. The last frame stays.
class VideoFrames extends ConsumerStatefulWidget {
  const VideoFrames({
    super.key,
    required this.path,
    required this.play,
    required this.pixels,
    required this.onFailed,
    required this.builder,
    this.still = true,
    this.first,
  });
  final String path;
  final bool play;

  /// The space to cover, in pixels of the monitor.
  final Size pixels;
  final ValueChanged<BannerProblem> onFailed;
  final Widget Function(BuildContext, ValueListenable<ui.Image?>) builder;

  /// Whether to read one frame when the video may not move.
  final bool still;

  /// Shown until the video runs. It stays the caller's.
  final ui.Image? first;
  @override
  ConsumerState<VideoFrames> createState() => _VideoFramesState();
}

class _VideoFramesState extends ConsumerState<VideoFrames> {
  late final frames = ValueNotifier<ui.Image?>(widget.first?.clone());
  BannerDecoder? decoder;

  /// What the decoder is doing: whether it plays, and for which space.
  (bool, Size)? job;

  void sync() {
    final moves = bannerMoves(context, play: widget.play);
    // Without motion one frame is enough, and it is kept.
    final wanted = moves
        ? (true, widget.pixels)
        : widget.still && frames.value == null && BannerActivity.of(context)
        ? (false, Size.zero)
        : null;
    if (wanted == job) return;
    job = wanted;
    decoder?.close();
    decoder = null;
    if (wanted != null) {
      final own = decoder = ref.read(bannerDecoderProvider)();
      unawaited(read(own, moves));
    }
  }

  Future<void> read(BannerDecoder own, bool moves) async {
    bool stale() => !mounted || decoder != own;
    void fail(BannerProblem problem) {
      if (stale()) return;
      own.close();
      widget.onFailed(problem);
    }

    try {
      final info = await own.probe(widget.path);
      if (stale()) return;
      final size = FrameSize.cover(
        info.width,
        info.height,
        widget.pixels.width,
        widget.pixels.height,
      );
      Future<void> show(Uint8List pixels) async {
        final image = await rgbaImage(pixels, size);
        if (stale()) return image.dispose();
        final old = frames.value;
        frames.value = image;
        old?.dispose();
        // The next frame waits until this one was drawn.
        await SchedulerBinding.instance.endOfFrame;
      }

      if (moves) {
        own.play(
          widget.path,
          size,
          onFrame: show,
          onFailed: () => fail(BannerProblem.unavailable),
        );
      } else {
        await show(await own.frame(widget.path, size));
      }
    } on BannerException catch (e) {
      fail(e.problem);
    } on Object {
      fail(BannerProblem.unavailable);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(VideoFrames old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  void dispose() {
    decoder?.close();
    frames.value?.dispose();
    frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, frames);
}
