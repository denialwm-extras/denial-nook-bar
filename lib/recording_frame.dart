// SPDX-License-Identifier: GPL-3.0-only
/// Moving the recording control never changes its identity or presence.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'options.dart';
import 'look.dart';
import 'panel_area.dart';
import 'recording_chip.dart';
import 'recording_controller.dart';
import 'recording_geometry.dart';
import 'smooth.dart';
import 'state.dart';

class RecordingControlFrame extends ConsumerStatefulWidget {
  const RecordingControlFrame({
    super.key,
    required this.environment,
    this.layout,
  });
  final ShellSurfaceEnvironment environment;
  final DisplayLayout? layout;
  @override
  ConsumerState<RecordingControlFrame> createState() => _FrameState();
}

class _FrameState extends ConsumerState<RecordingControlFrame> {
  /// Where the person dragged it, before anything pushes it aside, and the
  /// same from before the current drag.
  Rect? _moving, _before;
  Rect? _start;
  Offset? _pointer;
  int? _pointerId;
  int _horizontal = 0, _vertical = 0;
  bool _dragged = false, _slow = false;
  Duration? _lastDown;

  /// Where a press found it. A press beside the open sidebar closes that, and
  /// what is pressed must not leave from under the pointer.
  Offset? _held;
  int? _heldId;

  /// [_shown] is what the last layout gave. [_size] is the control's own size,
  /// which a warning never changes.
  Rect _area = Rect.zero, _shown = Rect.zero;
  Size _size = chipSize;
  MouseCursor _cursor = SystemMouseCursors.move;
  final _content = GlobalKey();

  bool get _dragging => _pointerId != null && _dragged;

  /// Which edges [at] holds, counted from the corner of the control. They
  /// reach 6 out and 2 in. A warning has none: it can only be moved.
  (int, int) _edges(Offset at) {
    if (_slow) return (0, 0);
    int edge(double v, double size) => v < 2
        ? -1
        : v > size - 2
        ? 1
        : 0;
    return (edge(at.dx, _shown.width), edge(at.dy, _shown.height));
  }

  bool _onButton(Offset at) {
    final result = BoxHitTestResult();
    (_content.currentContext?.findRenderObject() as RenderBox?)?.hitTest(
      result,
      position: at,
    );
    return result.path.any(
      (e) => switch (e.target) {
        RenderMetaData(:final metaData) => metaData == recordingButton,
        _ => false,
      },
    );
  }

  void _hover(PointerHoverEvent e) {
    if (_pointerId != null) return;
    final (x, y) = _edges(e.localPosition - const Offset(6, 6));
    final cursor = x != 0 && y != 0
        ? (x == y
              ? SystemMouseCursors.resizeUpLeftDownRight
              : SystemMouseCursors.resizeUpRightDownLeft)
        : x != 0
        ? SystemMouseCursors.resizeLeftRight
        : y != 0
        ? SystemMouseCursors.resizeUpDown
        : SystemMouseCursors.move;
    if (_cursor != cursor) setState(() => _cursor = cursor);
  }

  @override
  void initState() {
    super.initState();
    sidebar.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    sidebar.removeListener(_changed);
    super.dispose();
  }

  void _reset() {
    recordingControlPlace.save(ref, recordingControlPlace.initial);
    setState(() => _moving = null);
  }

  void _down(PointerDownEvent e) {
    if (_heldId == null) {
      _heldId = e.pointer;
      _held = _shown.topLeft;
    }
    if (_pointerId != null || e.buttons != kPrimaryButton) return;
    final (x, y) = _edges(e.localPosition - const Offset(6, 6));
    final move = x == 0 && y == 0;
    // Buttons own their gestures. A press dragged away never moves the frame.
    if (move && _onButton(e.localPosition)) return;
    // Counted here: a double tap recognizer would delay Stop.
    if (move &&
        !_slow &&
        _lastDown != null &&
        e.timeStamp - _lastDown! < const Duration(milliseconds: 300)) {
      _lastDown = null;
      _reset();
      return;
    }
    _lastDown = move ? e.timeStamp : null;
    setState(() {
      _pointerId = e.pointer;
      _pointer = e.position;
      _start = _shown;
      _before = _moving;
      _horizontal = x;
      _vertical = y;
      _dragged = false;
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointerId) return;
    final delta = e.position - _pointer!;
    final threshold = e.kind == PointerDeviceKind.touch ? 18 : 6;
    if (!_dragged && delta.distance < threshold) return;
    _lastDown = null;
    setState(() {
      _dragged = true;
      if (_horizontal == 0 && _vertical == 0) {
        // A warning is larger, and leaves the control's own size alone.
        _moving = containControl(_start!.shift(delta), _area).topLeft & _size;
        return;
      }
      Rect sized(double least) =>
          resizeControl(_start!, delta, _horizontal, _vertical, _area, least);
      // How wide it must be follows from how high it gets.
      _moving = _whole(sized(leastControlWidth(context, sized(0).height)));
    });
  }

  /// Wide enough for the time and Stop, and inside of the work area.
  Rect _whole(Rect r) => containControl(
    Rect.fromLTWH(
      r.left,
      r.top,
      math.max(leastControlWidth(context, r.height), r.width),
      r.height,
    ),
    _area,
  );

  void _letGo() {
    _heldId = null;
    _held = null;
  }

  void _release() {
    _pointerId = null;
    _pointer = null;
    _start = null;
    _before = null;
  }

  void _end(PointerEvent e, {bool cancel = false}) {
    if (e.pointer == _heldId) setState(_letGo);
    if (e.pointer != _pointerId) return;
    if (cancel) {
      _moving = _before;
    } else if (_dragged && !_slow) {
      final places = ControlPlace.read(
        recordingControlPlace.read(ref.read(shellSettingsProvider)),
      );
      places[widget.environment.output.name] = ControlPlace.of(_moving!, _area);
      recordingControlPlace.save(
        ref,
        jsonEncode(places.map((name, p) => MapEntry(name, p.toJson()))),
      );
    }
    setState(_release);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      shellSettingsProvider.select((s) => recordingControlPlace.read(s)),
      (before, after) {
        if (_pointerId == null && before != after && mounted) {
          setState(() => _moving = null);
        }
      },
    );
    final e = widget.environment;
    final look = SidebarLook.of(context);
    final state = ref.watch(recordingProvider);
    final stored = ControlPlace.read(
      recordingControlPlace.read(ref.watch(shellSettingsProvider)),
    )[e.output.name];
    final insets = panelInsets(e, widget.layout);
    final size = e.output.logicalRect.size;
    _area = Rect.fromLTRB(
      math.max(9, insets.left + 5),
      insets.top + 5,
      size.width - insets.right - 5,
      size.height - insets.bottom - 5,
    );
    if (e.locked) _letGo();
    if (e.locked && _pointerId != null) {
      _moving = _before;
      _release();
    }
    final base =
        _moving ??
        stored?.inArea(_area) ??
        chipRect(e, widget.layout, region: state.region);
    final line = _whole(base);
    _size = line.size;
    _slow = state.slow;
    final card = _slow && state.stopControl != StopControl.waiting;
    // Endless: as high as what is in it.
    final Size(:width, :height) = card
        ? Size(math.min(warningWidth, _area.width), double.infinity)
        : _slow
        ? Size(
            math.min(
              math.max(line.width, waitingWidth(context, line.height)),
              _area.width,
            ),
            math.max(line.height, chipSize.height),
          )
        : line.size;
    final obstacles = [
      if (sidebar.opened && sidebar.monitor == e.output.monitorId)
        Rect.fromLTWH(
          0,
          0,
          insets.left + panelWidth + 2 * panelMargin,
          size.height,
        ),
      // A saved position avoids the region until the person explicitly moves
      // it.
      if (_moving == null) ?_regionHere(state.region),
    ];
    Rect place(Size child) {
      var rect = _slow
          ? containControl(base.topLeft & child, _area)
          : line.topLeft & child;
      if (_dragging) return _shown = rect;
      if (_held case final at?) {
        rect = containControl(at & child, _area);
      } else {
        for (final obstacle in obstacles) {
          rect = avoidControl(rect, obstacle, _area);
        }
      }
      return _shown = rect;
    }

    return CustomSingleChildLayout(
      delegate: _Place(width, height, _area.height, place),
      child: ShellInputRegion(
        debugLabel: 'Screen recording',
        // The host keeps routing the pressed pointer outside its bounds.
        // Changing policy changes the SDK wrapper and would unmount Stop.
        pointerPolicy: ShellPointerPolicy.childBounds,
        child: MouseRegion(
          cursor: _cursor,
          onHover: _hover,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _end,
            onPointerCancel: (e) => _end(e, cancel: true),
            child: Padding(
              key: _content,
              padding: const EdgeInsets.all(6),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: SmoothBox(
                  border: _dragging
                      ? Border.all(color: look.accent, width: 2 * look.pixel)
                      : null,
                  borderRadius: look.radius(card ? 19 : height / 2),
                ),
                child: RecordingChip(
                  monitor: e.output.monitorId,
                  width: width,
                  height: card ? chipSize.height : height,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The recorded [region] in the units of this surface.
  Rect? _regionHere(Rect? region) {
    final e = widget.environment;
    final output = widget.layout?.outputs
        .where((o) => o.monitorId == e.output.monitorId)
        .firstOrNull;
    if (region == null || output == null) return null;
    final scale = e.shellScale > 0 ? e.shellScale : 1.0;
    final r = region.shift(-output.logicalRect.topLeft);
    return Rect.fromLTRB(
      r.left / scale,
      r.top / scale,
      r.right / scale,
      r.bottom / scale,
    );
  }
}

/// Places the control once its size is known, so a warning is as high as its
/// text needs. Only the numbers change: another parent would unmount Stop.
class _Place extends SingleChildLayoutDelegate {
  _Place(this.width, this.height, this.most, this.place);
  final double width, height, most;
  final Rect Function(Size child) place;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: width + 12,
        maxWidth: width + 12,
        minHeight: height.isFinite ? height + 12 : 0,
        maxHeight: (height.isFinite ? height : most) + 12,
      );

  @override
  Offset getPositionForChild(Size size, Size child) =>
      place(Size(child.width - 12, child.height - 12)).topLeft -
      const Offset(6, 6);

  @override
  bool shouldRelayout(_Place old) => true;
}
