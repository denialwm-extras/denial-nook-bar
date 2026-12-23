// SPDX-License-Identifier: GPL-3.0-only
/// Slides the panel in from the left and out again.
library;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/widgets.dart';

import 'banner_media.dart';
import 'panel_presence.dart';

const slideOpen = Duration(milliseconds: 270);
const slideClose = Duration(milliseconds: 240);
const slideCapture = Duration(milliseconds: 180);
const backdropOpen = Duration(milliseconds: 50);
const reducedFade = Duration(milliseconds: 100);

/// How much of each layer shows. [fill] is the panel's own color, which fades
/// with the backdrop unless [content] already fades everything.
class SlideFade {
  const SlideFade({
    this.backdrop = kAlwaysCompleteAnimation,
    this.fill = kAlwaysCompleteAnimation,
    this.content = kAlwaysCompleteAnimation,
  });
  final Animation<double> backdrop;
  final Animation<double> fill;
  final Animation<double> content;
}

/// Keeps the child until it has left, and nothing at all after that.
class SidebarSlide extends StatefulWidget {
  const SidebarSlide({
    super.key,
    required this.open,
    required this.distance,
    required this.builder,
    this.instant = false,
    this.forCapture = false,
  });
  final bool open;

  /// Skips the way out, as when the screen locks.
  final bool instant;

  /// Leaves faster, and at once with reduced motion.
  final bool forCapture;

  /// How far to the left the closed panel is.
  final double distance;

  /// Gets the same [SlideFade] until the panel turns around.
  final Widget Function(SlideFade fade) builder;
  @override
  State<SidebarSlide> createState() => _SidebarSlideState();
}

class _SidebarSlideState extends State<SidebarSlide>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && !widget.open) {
        setState(() => show(false));
      }
    });
  bool shown = false;
  void show(bool value) {
    shown = value;
    panelPresence.set(this, shown: value);
  }

  bool reduced = false;
  Animation<double> position = kAlwaysDismissedAnimation;
  Animation<double> opacity = kAlwaysDismissedAnimation;
  SlideFade fade = const SlideFade();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.open && !shown) go();
  }

  @override
  void didUpdateWidget(SidebarSlide old) {
    super.didUpdateWidget(old);
    if (!widget.open &&
        (widget.instant ||
            widget.forCapture && liquidMotionReducedOf(context))) {
      controller.stop();
      position = opacity = kAlwaysDismissedAnimation;
      show(false);
    } else if (widget.open != old.open) {
      go();
    }
  }

  /// Starts from wherever the panel is now, so turning around never jumps.
  void go() {
    final open = widget.open;
    if (!open && !shown) return;
    reduced = liquidMotionReducedOf(context);
    final fromPosition = position.value, fromOpacity = opacity.value;
    final length = reduced
        ? reducedFade
        : open
        ? slideOpen
        : widget.forCapture
        ? slideCapture
        : slideClose;
    final fading = reduced || !open ? length : backdropOpen;
    Animation<double> toward(double from, Curve curve) => controller.drive(
      Tween(begin: from, end: open ? 1.0 : 0.0).chain(CurveTween(curve: curve)),
    );
    controller
      ..stop()
      ..value = 0
      ..duration = Motion.scaled(length);
    position = toward(
      fromPosition,
      open
          ? Motion.md3EmphasizedDecelerate
          : widget.forCapture
          ? const Cubic(0.4, 0, 1, 1)
          : Motion.md3EmphasizedAccelerate,
    );
    opacity = toward(
      fromOpacity,
      Interval(0, fading.inMicroseconds / length.inMicroseconds),
    );
    fade = reduced
        ? SlideFade(backdrop: opacity, content: opacity)
        : SlideFade(backdrop: opacity, fill: opacity);
    show(true);
    controller.forward();
  }

  @override
  void dispose() {
    panelPresence.set(this, shown: false);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!shown) return const SizedBox.expand();
    return IgnorePointer(
      ignoring: !widget.open,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) => Transform.translate(
          offset: Offset(
            reduced ? 0 : -widget.distance * (1 - position.value),
            0,
          ),
          child: BannerActivity(
            active: widget.open && controller.isCompleted,
            child: child!,
          ),
        ),
        child: widget.builder(fade),
      ),
    );
  }
}
