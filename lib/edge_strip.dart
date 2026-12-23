// SPDX-License-Identifier: GPL-3.0-only
/// The invisible strip at the left screen edge that opens the sidebar.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/input.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Logical pixels. The same thickness as the host's own hover edges.
const edgeStripWidth = 8.0;

/// The strip leaves the corners, a bar and most of a scroll bar alone.
const edgeStripHeightFraction = 0.5;

/// How long a mouse rests on the strip before the sidebar opens.
const edgeDwell = Duration(milliseconds: 180);

/// A pointer reported this soon after the strip appears was already there.
const edgeSettle = Duration(milliseconds: 400);

/// How far inward a finger travels before the sidebar opens.
const edgeSwipeDistance = 40.0;

/// The strip on the left of [area], halfway up its height. [area] is what a bar
/// or reservation leaves, counted from the output's corner, and the edges fall
/// on whole device pixels at [scale].
Rect edgeStripBounds({required Rect area, required double scale}) {
  final s = scale > 0 ? scale : 1.0;
  double snap(double v) => (v * s).round() / s;
  final height = area.height * edgeStripHeightFraction;
  final top = area.top + (area.height - height) / 2;
  return Rect.fromLTRB(
    snap(area.left),
    snap(top),
    snap(math.min(area.right, area.left + edgeStripWidth)),
    snap(top + height),
  );
}

/// Exists only while the strip is active, so each mount is a fresh start: a
/// pointer already on the edge must leave it once before it can open anything.
class EdgeStrip extends StatefulWidget {
  const EdgeStrip({super.key, required this.onOpen});
  final VoidCallback onOpen;
  @override
  State<EdgeStrip> createState() => _EdgeStripState();
}

class _EdgeStripState extends State<EdgeStrip> {
  Timer? dwell;
  late final Timer settle;
  bool settling = true;
  bool armed = true;
  Offset travel = Offset.zero;

  @override
  void initState() {
    super.initState();
    settle = Timer(edgeSettle, () => settling = false);
  }

  @override
  void dispose() {
    dwell?.cancel();
    settle.cancel();
    super.dispose();
  }

  void disarm() {
    dwell?.cancel();
    armed = false;
  }

  void enter(PointerEnterEvent event) {
    // Already here when the strip appeared, or dragging something.
    if (settling || event.buttons != 0) disarm();
    if (!armed || event.kind != PointerDeviceKind.mouse) return;
    dwell?.cancel();
    dwell = Timer(edgeDwell, widget.onOpen);
  }

  void leave(PointerExitEvent event) {
    dwell?.cancel();
    settling = false;
    armed = true;
  }

  void swipe(DragUpdateDetails details) {
    final before = travel;
    travel += details.delta;
    bool reached(Offset v) => v.dx >= edgeSwipeDistance && v.dx > v.dy.abs();
    if (reached(travel) && !reached(before)) widget.onOpen();
  }

  @override
  Widget build(BuildContext context) => ShellInputRegion(
    debugLabel: 'Sidebar edge',
    child: MouseRegion(
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: enter,
      onExit: leave,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse) disarm();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          supportedDevices: const {PointerDeviceKind.touch},
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (_) => travel = Offset.zero,
          onPanUpdate: swipe,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}
