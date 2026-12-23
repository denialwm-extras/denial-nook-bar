// SPDX-License-Identifier: GPL-3.0-only
/// The small control that stays on the screen during a recording, wherever the
/// sidebar is.
library;

import 'dart:math' as math;
import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_parts.dart';
import 'controls.dart';
import 'look.dart';
import 'panel_area.dart';
import 'recording_controller.dart';
import 'smooth.dart';

const chipSize = Size(300, 48);

/// The warning, once the recorder is slow. Its text makes the height.
const warningWidth = 340.0;

/// Marks the buttons for the frame around the chip: what is pressed there is
/// not a drag.
const recordingButton = #recordingButton;

/// 14 up to the usual height, 18 at the largest.
double _font(double height) => 14 + ((height - 48) / 4).clamp(0.0, 4.0);
double _buttonHeight(double height) => (height - 8).clamp(32.0, 56.0);

double _textWidth(BuildContext context, String text, double size) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: size,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

/// A button with its icon and word: the icon, a gap of 6 and 14 at each end.
double _wordWidth(BuildContext context, String label, double height) =>
    _textWidth(context, label, _font(height) - 1) + _font(height) + 4 + 34;

/// All of the recording row but its button. The room for an hour is always
/// kept, so nothing moves when it is reached.
double _besideStop(BuildContext context, double height) =>
    44 + _textWidth(context, '0:00:00', _font(height));

const _starting = 'Starting…';

/// A button without its word, beside the time or the shortest text.
double leastControlWidth(BuildContext context, double height) => math.max(
  144,
  math.max(44, _buttonHeight(height)) +
      math.max(
        _besideStop(context, height),
        28 + _textWidth(context, _starting, _font(height)),
      ),
);

const _waiting = 'Still stopping…';

/// The row after Keep waiting.
double waitingWidth(BuildContext context, double height) {
  final least = math.max(height, chipSize.height);
  return 16 +
      18 +
      8 +
      _textWidth(context, _waiting, _font(least)) +
      8 +
      _wordWidth(context, 'Force stop', least) +
      4;
}

/// Where the chip goes, counted from the output's top left corner in shell
/// units: below the bar and beside the place of the sidebar, unless that would
/// put it over the [region] that is recorded.
Rect chipRect(
  ShellSurfaceEnvironment e,
  DisplayLayout? layout, {
  Rect? region,
  double height = 48,
}) {
  final insets = panelInsets(e, layout);
  final size = e.output.logicalRect.size;
  final width = math.min(chipSize.width, size.width - 2 * panelMargin);
  final right = size.width - insets.right - panelMargin - width;
  final centre = (size.width - width) / 2;
  final sidebarEnd = insets.left + panelWidth + 2 * panelMargin;
  final left = math.max(
    panelMargin,
    centre >= sidebarEnd ? math.min(centre, right) : right,
  );
  final top = insets.top + panelMargin;
  final bottom = size.height - insets.bottom - panelMargin - height;
  final places = [
    for (final x in {left, math.max(panelMargin, right)})
      for (final y in [top, math.max(top, bottom)])
        Rect.fromLTWH(x, y, width, height),
  ];
  final output = layout?.outputs
      .where((o) => o.monitorId == e.output.monitorId)
      .firstOrNull;
  if (region == null || output == null) return places.first;
  final origin = output.logicalRect.topLeft;
  final scale = e.shellScale > 0 ? e.shellScale : 1.0;
  final taken = Rect.fromLTRB(
    (region.left - origin.dx) / scale,
    (region.top - origin.dy) / scale,
    (region.right - origin.dx) / scale,
    (region.bottom - origin.dy) / scale,
  );
  return places.where((p) => !p.overlaps(taken)).firstOrNull ?? places.first;
}

class RecordingChip extends ConsumerStatefulWidget {
  const RecordingChip({
    super.key,
    required this.monitor,
    this.width = 300,
    this.height = 48,
  });
  final int monitor;
  final double width, height;
  @override
  ConsumerState<RecordingChip> createState() => _RecordingChipState();
}

class _RecordingChipState extends ConsumerState<RecordingChip> {
  @override
  void initState() {
    super.initState();
    // Only after it was laid out and painted once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) chipPresence.set(this, widget.monitor);
    });
  }

  @override
  void dispose() {
    _arming?.cancel();
    chipPresence.set(this, null);
    super.dispose();
  }

  Timer? _arming;
  bool _armed = false;
  StopControl? _armedFor;

  /// The card replaces the contents, never the widget that proves presence.
  Widget _slow(RecordingState state, RecordingController control) {
    // Each change of the buttons arms them anew: the second press of a double
    // click must not land on a Force stop that has only just appeared.
    if (_armedFor != state.stopControl) {
      _armedFor = state.stopControl;
      _arming?.cancel();
      _arming = null;
      _armed = false;
    }
    _arming ??= Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _armed = true);
    });
    final look = SidebarLook.of(context);
    final mode = state.stopControl;
    if (mode == StopControl.waiting) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Icon(Icons.warning_amber, size: 18, color: look.colors.error),
            const SizedBox(width: 8),
            Expanded(child: _text(_waiting, 'Stopping…')),
            const SizedBox(width: 8),
            _button(
              'Force stop',
              Icons.dangerous_outlined,
              _armed ? control.force : null,
              color: look.colors.error,
              foreground: look.colors.onError,
            ),
          ],
        ),
      );
    }
    final forcing = mode == StopControl.forcing;
    final failed = mode == StopControl.failed;
    return Semantics(
      liveRegion: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Icons.warning_amber, size: 20, color: look.colors.error),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        forcing
                            ? 'Force stopping…'
                            : failed
                            ? 'Could not stop the recorder'
                            : 'Your screen may still be recording',
                        style: const TextStyle(
                          fontSize: 14,
                          height: 20 / 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        forcing
                            ? 'Checking that the recorder has ended.'
                            : failed
                            ? 'Your screen may still be recording. Try again.'
                            : 'The recorder has not finished after 10 seconds. '
                                  'Force stop ends it now, '
                                  '${state.started == null ? 'and no file is '
                                            'kept' : 'but the video may be '
                                            'incomplete'}.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 18 / 13,
                          color: look.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!forcing) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _marked(
                    PillButton(
                      'Keep waiting',
                      _armed ? control.keepWaiting : null,
                      height: 40,
                    ),
                  ),
                  _marked(
                    PillButton(
                      failed ? 'Try again' : 'Force stop',
                      _armed ? control.force : null,
                      kind: PillKind.danger,
                      height: 40,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _marked(Widget button) => MetaData(
    metaData: recordingButton,
    behavior: HitTestBehavior.opaque,
    child: button,
  );

  /// Large text in a low control gets a lower line, or it would hang below the
  /// middle.
  TextStyle get _style {
    final size = _font(widget.height);
    final room =
        _buttonHeight(widget.height) /
        MediaQuery.textScalerOf(context).scale(size);
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w500,
      height: room < 20 / 14 - 0.001 ? room : null,
    );
  }

  /// One line: [short] where [long] has no room.
  Widget _text(String long, [String? short]) => Semantics(
    liveRegion: true,
    child: LayoutBuilder(
      builder: (context, box) => Text(
        short == null ||
                _textWidth(context, long, _style.fontSize!) <= box.maxWidth
            ? long
            : short,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: _style,
      ),
    ),
  );

  /// A button of the row. Without room for its word only the icon is left, and
  /// [name] says what it does.
  Widget _button(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    String? name,
    double? room,
    required Color color,
    required Color foreground,
  }) {
    final height = _buttonHeight(widget.height);
    final least = math.max(44.0, height);
    final word =
        room == null || room >= _wordWidth(context, label, widget.height);
    return _marked(
      Pressable(
        label: word ? label : name ?? label,
        tooltip: word ? null : name ?? label,
        onTap: onTap,
        radius: height / 2,
        color: onTap == null ? SidebarLook.of(context).block : color,
        foreground: onTap == null
            ? SidebarLook.of(context).colors.onSurface
            : foreground,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: height,
            minWidth: !word || room == null
                ? least
                : room.clamp(least, math.max(least, 114)),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: word ? 14 : 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Icon(icon, size: _style.fontSize! + 4),
                if (word)
                  Text(
                    label,
                    maxLines: 1,
                    style: _style.copyWith(fontSize: _style.fontSize! - 1),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final state = ref.watch(recordingProvider);
    final control = ref.read(recordingProvider.notifier);
    final started = state.started;
    if (!state.slow) {
      _arming?.cancel();
      _arming = null;
      _armed = false;
      _armedFor = null;
    }
    final card = state.slow && state.stopControl != StopControl.waiting;
    final radius = look.radius(card ? 19 : widget.height / 2);
    final content = Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Screen recording',
      child: Container(
        decoration: SmoothBox(
          color: look.colors.surfaceContainerLow.withValues(
            alpha: math.max(
              look.panelOpacity,
              look.blur > 0 ? blurredFloor : sharpFloor,
            ),
          ),
          border: look.hairline == null
              ? null
              : Border.all(
                  color: look.hairline!,
                  width: look.pixel,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
          borderRadius: radius,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: state.slow
              ? _slow(state, control)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                  child: Row(
                    children: switch (state.step) {
                      RecordingStep.recording when started != null => [
                        Expanded(
                          child: Tooltip(
                            message: 'Drag to move. Drag an edge to resize.',
                            excludeFromSemantics: true,
                            // A long press is the start of a slow drag.
                            triggerMode: TooltipTriggerMode.manual,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 12,
                                  color: look.colors.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Elapsed(started, style: _style),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _button(
                          'Stop',
                          Icons.stop,
                          control.stop,
                          name: 'Stop recording',
                          room:
                              widget.width -
                              _besideStop(context, widget.height),
                          color: look.accent,
                          foreground: look.onAccent,
                        ),
                      ],
                      RecordingStep.saving => [
                        Expanded(child: _text('Saving recording…', 'Saving…')),
                      ],
                      _ => [
                        Expanded(
                          child: _text('Starting recording…', _starting),
                        ),
                        const SizedBox(width: 8),
                        _button(
                          'Cancel',
                          Icons.close,
                          state.cancelled ? null : control.cancel,
                          // What the shorter text leaves.
                          room:
                              widget.width -
                              28 -
                              _textWidth(context, _starting, _style.fontSize!),
                          color: look.block,
                          foreground: look.colors.onSurface,
                        ),
                      ],
                    },
                  ),
                ),
        ),
      ),
    );
    return ShellBackdropBlur(
      separateChild: true,
      strength: look.blur,
      borderRadius: radius,
      child: content,
    );
  }
}
