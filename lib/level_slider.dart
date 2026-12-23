// SPDX-License-Identifier: GPL-3.0-only
/// The thick slider of the first page and of the screens.
library;

import 'dart:math';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'look.dart';
import 'smooth.dart';

/// A level from 0 to 1. A press, a drag, the wheel and the keys move it.
class LevelSlider extends StatefulWidget {
  const LevelSlider({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.onChanged,
    this.onStart,
    this.onCommit,
    this.muted = false,
    this.reason,
    this.max = 100,
    this.interactionKey,
  });
  final String label;

  /// The percent shown when the level is 1. The keys and the wheel move in
  /// this scale.
  final int max;

  /// Identity of the device whose level this gesture changes.
  final Object? interactionKey;

  /// Null when the level is not known.
  final double? value;
  final IconData icon;

  /// Null when the level cannot be changed.
  final ValueChanged<double>? onChanged;
  final VoidCallback? onStart;

  /// Called once, with the last level of a drag, a press, a wheel turn or a
  /// key.
  final ValueChanged<double>? onCommit;

  /// Drawn without the accent. The owner turns the sound on when it moves.
  final bool muted;

  /// Why the level cannot be changed, for a tooltip.
  final String? reason;
  @override
  State<LevelSlider> createState() => _LevelSliderState();
}

class _LevelSliderState extends State<LevelSlider> {
  final link = LayerLink();
  final bubble = OverlayPortalController();

  /// Where the pointer has it, until it is let go.
  double? held;
  ValueChanged<double>? finish;
  bool pressed = false, hovered = false, focused = false;
  double width = 0;
  // A target change invalidates the whole pointer sequence. Further updates
  // from that finger belong to the old target, even if the new one is enabled.
  bool invalidPointer = false;
  final pointers = <int>{};

  bool get enabled => widget.value != null && widget.onChanged != null;
  double get level => (held ?? widget.value ?? 0).clamp(0.0, 1.0);
  bool get ring => focused && keyboardNavigation.value;

  void navigated() {
    if (focused) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    keyboardNavigation.addListener(navigated);
  }

  @override
  void dispose() {
    final last = held;
    held = null;
    final commit = finish;
    if (last != null) scheduleMicrotask(() => commit?.call(last));
    keyboardNavigation.removeListener(navigated);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LevelSlider old) {
    super.didUpdateWidget(old);
    if (!enabled || old.interactionKey != widget.interactionKey) {
      invalidPointer = true;
      final last = held;
      final commit = finish;
      held = null;
      finish = null;
      pressed = false;
      // OverlayPortal cannot be hidden during build. Clear the gesture now,
      // then hide its bubble and finish the original interaction after layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) bubble.hide();
        if (last != null) commit?.call(last);
      });
    }
  }

  double at(double x) => width <= _handle
      ? 0
      : ((x - _handle / 2) / (width - _handle)).clamp(0, 1);

  void hold(double value) {
    if (!enabled || invalidPointer) return;
    if (held == null) {
      finish = widget.onCommit;
      widget.onStart?.call();
    }
    setState(() => held = value);
    widget.onChanged!(value);
  }

  void release() {
    final last = held;
    bubble.hide();
    if (mounted) {
      setState(() {
        held = null;
        pressed = false;
      });
    }
    final commit = finish;
    finish = null;
    if (last != null) commit?.call(last);
  }

  /// One whole change, from a press, a wheel turn or a key.
  void put(double value) {
    if (!enabled) return;
    final next = value.clamp(0.0, 1.0);
    widget.onStart?.call();
    widget.onChanged!(next);
    widget.onCommit?.call(next);
  }

  int percentAt(double level) => (level * widget.max).round();

  /// In whole percent, so that repeated steps do not drift.
  void step(int by) => put((percentAt(level) + by) / widget.max);

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final colors = look.colors;
    final percent = percentAt(level);
    final quiet = !enabled || widget.muted;
    Widget result = LayoutBuilder(
      builder: (context, bounds) {
        width = bounds.maxWidth;
        final iconInFill = level > 0.88;
        final x = _handle / 2 + level * (width - _handle);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _Track(
                  level: level,
                  fill: quiet
                      ? colors.onSurface.withValues(alpha: 0.38)
                      : look.accent,
                  track: colors.secondaryContainer,
                  handle: quiet ? colors.onSurfaceVariant : look.accent,
                  handleWidth: pressed ? 2 : _handle,
                  outer: look.r(10),
                  pixel: look.pixel,
                  hover: hovered && enabled
                      ? colors.onSurface.withValues(alpha: 0.08)
                      : null,
                ),
              ),
            ),
            Positioned(
              right: iconInFill ? width - x + 4 + 2 + 10 : 10,
              top: 10,
              child: Icon(
                widget.icon,
                size: 20,
                color: iconInFill && !quiet
                    ? look.onAccent
                    : iconInFill
                    ? colors.onSurface
                    : colors.onSecondaryContainer.withValues(
                        alpha: enabled ? 1 : 0.62,
                      ),
              ),
            ),
            Positioned(
              left: x,
              top: 0,
              child: CompositedTransformTarget(
                link: link,
                child: const SizedBox.shrink(),
              ),
            ),
            if (ring)
              Positioned.fill(
                left: -4,
                right: -4,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: SmoothBox(
                      border: Border.all(color: colors.onSurface, width: 2),
                      borderRadius: look.radius(12),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
    result = OverlayPortal(
      controller: bubble,
      overlayChildBuilder: (context) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: link,
          targetAnchor: Alignment.topCenter,
          followerAnchor: Alignment.bottomCenter,
          offset: const Offset(0, -2),
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: SmoothBox(
                color: colors.inverseSurface,
                borderRadius: look.radius(8),
              ),
              child: Text(
                '$percent%',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onInverseSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
      child: result,
    );
    result = Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: widget.label,
      value: widget.value == null
          ? widget.reason ?? 'Unavailable'
          : '$percent percent${widget.muted ? ', muted' : ''}',
      increasedValue: enabled
          ? '${min(widget.max, percent + 5)} percent'
          : null,
      decreasedValue: enabled ? '${max(0, percent - 5)} percent' : null,
      onIncrease: enabled ? () => step(5) : null,
      onDecrease: enabled ? () => step(-5) : null,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: (event) {
          // Another finger must not re-arm an invalidated sequence.
          if (pointers.isEmpty) invalidPointer = false;
          pointers.add(event.pointer);
        },
        onPointerUp: (event) => pointers.remove(event.pointer),
        onPointerCancel: (event) => pointers.remove(event.pointer),
        onPointerSignal: !enabled
            ? null
            : (event) {
                if (event is! PointerScrollEvent) return;
                final delta = event.scrollDelta;
                final turn = delta.dy != 0 ? -delta.dy : delta.dx;
                if (turn == 0) return;
                GestureBinding.instance.pointerSignalResolver.register(
                  event,
                  (_) => step(turn > 0 ? 5 : -5),
                );
              },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          dragStartBehavior: DragStartBehavior.down,
          onTapDown: enabled ? (_) => setState(() => pressed = true) : null,
          onTapUp: enabled
              ? (d) {
                  setState(() => pressed = false);
                  if (!invalidPointer) put(at(d.localPosition.dx));
                }
              : null,
          onTapCancel: enabled
              ? () {
                  if (held == null) setState(() => pressed = false);
                }
              : null,
          onHorizontalDragStart: enabled
              ? (d) {
                  if (invalidPointer) return;
                  pressed = true;
                  bubble.show();
                  hold(at(d.localPosition.dx));
                }
              : null,
          onHorizontalDragUpdate: enabled
              ? (d) => hold(at(d.localPosition.dx))
              : null,
          onHorizontalDragEnd: enabled ? (_) => release() : null,
          onHorizontalDragCancel: enabled ? release : null,
          child: result,
        ),
      ),
    );
    if (!enabled && widget.reason != null) {
      result = Tooltip(
        message: widget.reason,
        excludeFromSemantics: true,
        child: result,
      );
    }
    return SizedBox(
      height: 40,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        includeFocusSemantics: false,
        onFocusChange: (v) => setState(() => focused = v),
        onShowHoverHighlight: (v) => setState(() => hovered = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight): _Move(5),
          SingleActivator(LogicalKeyboardKey.arrowUp): _Move(5),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _Move(-5),
          SingleActivator(LogicalKeyboardKey.arrowDown): _Move(-5),
          SingleActivator(LogicalKeyboardKey.pageUp): _Move(10),
          SingleActivator(LogicalKeyboardKey.pageDown): _Move(-10),
          SingleActivator(LogicalKeyboardKey.home): _Move(-100),
          SingleActivator(LogicalKeyboardKey.end): _Move(100),
        },
        actions: {
          _Move: CallbackAction<_Move>(
            onInvoke: (move) {
              step(move.by);
              return null;
            },
          ),
        },
        child: result,
      ),
    );
  }
}

const double _handle = 4;

class _Move extends Intent {
  const _Move(this.by);
  final int by;
}

class _Track extends CustomPainter {
  const _Track({
    required this.level,
    required this.fill,
    required this.track,
    required this.handle,
    required this.handleWidth,
    required this.outer,
    required this.hover,
    required this.pixel,
  });
  final double level;
  final Color fill, track, handle;
  final double handleWidth;
  final double outer;
  final Color? hover;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 4.0, inner = Radius.circular(2);
    final far = Radius.circular(outer);
    final x = _handle / 2 + level * (size.width - _handle);
    final top = (size.height - 30) / 2, bottom = top + 30;
    void bar(double from, double to, Radius left, Radius right, Color color) {
      if (to - from < 1) return;
      final shape = RRect.fromLTRBAndCorners(
        from,
        top,
        to,
        bottom,
        topLeft: left,
        bottomLeft: left,
        topRight: right,
        bottomRight: right,
      );
      paintSmooth(
        canvas,
        shape,
        hover == null ? color : Color.alphaBlend(hover!, color),
        pixel,
      );
    }

    bar(0, x - handleWidth / 2 - gap, far, inner, fill);
    bar(x + handleWidth / 2 + gap, size.width, inner, far, track);
    paintSmooth(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: handleWidth,
          height: size.height,
        ),
        const Radius.circular(2),
      ),
      handle,
      pixel,
    );
  }

  @override
  bool shouldRepaint(_Track old) =>
      old.level != level ||
      old.fill != fill ||
      old.track != track ||
      old.handle != handle ||
      old.handleWidth != handleWidth ||
      old.outer != outer ||
      old.hover != hover ||
      old.pixel != pixel;
}
