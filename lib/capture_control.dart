// SPDX-License-Identifier: GPL-3.0-only
/// The capture buttons on the profile row, and the small menu they open.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_controller.dart';
import 'capture_parts.dart';
import 'capture_tools.dart';
import 'controls.dart';
import 'look.dart';
import 'recording_controller.dart';
import 'smooth.dart';

/// The width of [CaptureControl]: three targets of 40.
const captureWidth = 120.0;

/// When the recorder is not installed.
const noRecording = 'Screen recording unavailable';

RegionColors regionColors(SidebarLook look) => RegionColors(
  cover: look.colors.scrim.withValues(alpha: 0.55),
  border: look.accent,
);

class CaptureControl extends ConsumerWidget {
  const CaptureControl({
    super.key,
    required this.onCapture,
    required this.onMenu,
    required this.onSettings,
  });
  final VoidCallback onCapture;
  final VoidCallback onMenu;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(captureProvider);
    final recording = ref.watch(recordingProvider);
    final record = state.mode == CaptureMode.record;
    final area =
        state.area ??
        ref.watch<CaptureArea>(captureDefaultAreaProvider(state.mode));
    final programs = ref.watch(captureProgramsProvider).value;
    final unavailable = record
        ? recordingUnavailable(programs, area)
        : screenshotUnavailable(programs, area);
    if (recording.slow ||
        recording.step == RecordingStep.recording ||
        recording.step == RecordingStep.saving) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [_StopButton(recording), _settings()],
      );
    }
    final (String text, VoidCallback? onTap) = switch (state.step) {
      _ when recording.busy => (
        recording.step == RecordingStep.starting
            ? 'Starting recording… Cancel'
            : 'Preparing capture… Cancel',
        recording.cancelled
            ? null
            : ref.read(recordingProvider.notifier).cancel,
      ),
      CaptureStep.selecting => (
        'Cancel capture',
        ref.read(captureProvider.notifier).cancelSelection,
      ),
      CaptureStep.preparing ||
      CaptureStep.saving => ('Preparing capture…', null),
      CaptureStep.idle when unavailable != null => (unavailable, null),
      CaptureStep.idle => (
        '${record ? 'Start recording' : 'Take screenshot'} · ${area.label}',
        state.picking ? null : onCapture,
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 40,
          child: Pressable(
            label: text,
            tooltip: text,
            onTap: onTap,
            onMenu: recording.busy ? null : onMenu,
            radius: 20,
            child: Center(
              child: AnimatedContainer(
                duration: motion(context, 100),
                transform: Matrix4.translationValues(
                  state.step == CaptureStep.idle && !recording.busy ? 0 : -8,
                  0,
                  0,
                ),
                child: Icon(
                  state.step == CaptureStep.selecting || recording.busy
                      ? Icons.close
                      : record
                      ? Icons.videocam_outlined
                      : Icons.photo_camera_outlined,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        RoundButton(
          Icons.expand_more,
          'Capture options',
          recording.busy ? null : onMenu,
          size: 40,
        ),
        _settings(),
      ],
    );
  }

  Widget _settings() => SizedBox.square(
    dimension: 40,
    child: Pressable(
      label: 'Capture settings',
      tooltip: 'Capture settings',
      onTap: onSettings,
      radius: 20,
      child: const Center(child: _CameraGear()),
    ),
  );
}

/// In the place of the main button and its arrow, so that nothing else can be
/// started before the recording is saved.
class _StopButton extends ConsumerStatefulWidget {
  const _StopButton(this.recording);
  final RecordingState recording;
  @override
  ConsumerState<_StopButton> createState() => _StopButtonState();
}

class _StopButtonState extends ConsumerState<_StopButton> {
  Timer? _arming;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(_StopButton old) {
    super.didUpdateWidget(old);
    if (old.recording.slow != widget.recording.slow ||
        old.recording.stopControl != widget.recording.stopControl) {
      _arm();
    }
  }

  @override
  void dispose() {
    _arming?.cancel();
    super.dispose();
  }

  /// As on the control: the second press of a double click must not land on a
  /// Force stop that has only just appeared.
  void _arm() {
    _arming?.cancel();
    _armed = false;
    if (!widget.recording.slow) return;
    _arming = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _armed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final recording = widget.recording;
    final look = SidebarLook.of(context);
    final started = recording.started;
    final saving = recording.step == RecordingStep.saving;
    final slow = recording.slow;
    final control = ref.read(recordingProvider.notifier);
    final text = slow
        ? 'Force stop. The recorder has not ended, and '
              '${started == null ? 'no file is kept' : 'the file may be '
                        'incomplete'}.'
        : saving
        ? 'Saving recording…'
        : 'Stop recording';
    const style = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);
    return SizedBox(
      width: 80,
      height: 40,
      child: Pressable(
        label: text,
        tooltip: text,
        onTap: slow
            ? (_armed ? control.force : null)
            : saving
            ? null
            : control.stop,
        radius: 20,
        color: saving || slow ? look.block : look.accent,
        foreground: saving || slow ? look.colors.onSurface : look.onAccent,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: slow
                  ? const Text('Force stop', style: style)
                  : saving || started == null
                  ? const Text('Saving…', style: style)
                  : Row(
                      spacing: 4,
                      children: [
                        const Icon(Icons.stop, size: 18),
                        Elapsed(started, style: style),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A camera with a gear, so that it is not taken for Denial Settings.
class _CameraGear extends StatelessWidget {
  const _CameraGear();
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 22,
    child: Stack(
      children: [
        const Positioned(
          left: 0,
          top: 1,
          child: Icon(Icons.photo_camera_outlined, size: 18),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: SmoothBox(
              color: SidebarLook.of(context).colors.surfaceContainerLow,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.settings, size: 12),
          ),
        ),
      ],
    ),
  );
}

/// Choices side by side, 40 high, or one under the other when the text is too
/// large for that. The chosen one also has a check.
class CaptureChoices extends StatelessWidget {
  const CaptureChoices({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.unavailable = const {},
    this.check = true,
    this.autofocus = false,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Why a choice cannot be taken.
  final Map<int, String> unavailable;
  final bool check;

  /// Gives the chosen one the focus.
  final bool autofocus;

  static const _gap = 8.0, _padding = 8.0, _mark = 24.0;
  static const _text = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);

  bool _fits(BuildContext context, double width) {
    final room = (width - _gap * (labels.length - 1)) / labels.length;
    final text = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      return labels.every((label) {
        text
          ..text = TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(_text),
          )
          ..layout();
        return text.width + 2 * _padding + (check ? _mark : 0) <= room;
      });
    } finally {
      text.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    Widget choice(int i) => Pressable(
      label: unavailable[i] == null
          ? labels[i]
          : '${labels[i]}. ${unavailable[i]}',
      tooltip: unavailable[i],
      selected: i == selected,
      autofocus: autofocus && i == selected,
      onTap: unavailable[i] == null ? () => onSelected(i) : null,
      radius: 20,
      color: i == selected ? look.accent : look.block,
      foreground: i == selected ? look.onAccent : look.colors.onSurface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (check && i == selected)
                const SizedBox(
                  width: _mark,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(Icons.check, size: 18),
                  ),
                ),
              Flexible(child: Text(labels[i], style: _text)),
            ],
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) => _fits(context, bounds.maxWidth)
          ? Row(
              spacing: _gap,
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(child: choice(i)),
              ],
            )
          : Column(
              spacing: _gap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < labels.length; i++) choice(i)],
            ),
    );
  }
}

/// The menu, over the page. [anchor] is where the buttons are.
class CaptureMenu extends StatefulWidget {
  const CaptureMenu({
    super.key,
    required this.open,
    required this.anchor,
    required this.onClose,
  });
  final bool open;
  final Rect anchor;
  final VoidCallback onClose;
  @override
  State<CaptureMenu> createState() => _CaptureMenuState();
}

class _CaptureMenuState extends State<CaptureMenu>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(CaptureMenu old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    controller
      ..duration = motion(context, 120)
      ..reverseDuration = motion(context, 80);
    widget.open ? controller.forward() : controller.reverse();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, child) {
      if (!widget.open && controller.isDismissed) return const SizedBox();
      final t = const Cubic(0.2, 0, 0, 1).transform(controller.value);
      return IgnorePointer(
        ignoring: !widget.open,
        child: ExcludeFocus(
          excluding: !widget.open,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: widget.onClose,
                onSecondaryTap: widget.onClose,
              ),
              CustomSingleChildLayout(
                delegate: _Beside(widget.anchor),
                child: Transform.translate(
                  offset: Offset(0, 4 * (1 - t)),
                  child: Opacity(opacity: t, child: child),
                ),
              ),
            ],
          ),
        ),
      );
    },
    child: const _MenuCard(),
  );
}

/// Below the buttons, or above them when there is no room.
class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.anchor);
  final Rect anchor;
  static const _margin = 10.0, _gap = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: (constraints.maxWidth - 2 * _margin).clamp(0, 280),
        maxHeight: (constraints.maxHeight - 2 * _margin).clamp(
          0,
          double.infinity,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    double within(double at, double length, double room) {
      final most = room - length - _margin;
      return most < _margin ? _margin : at.clamp(_margin, most);
    }

    final below = anchor.bottom + _gap;
    return Offset(
      within(anchor.left, child.width, size.width),
      within(
        below + child.height + _margin <= size.height
            ? below
            : anchor.top - _gap - child.height,
        child.height,
        size.height,
      ),
    );
  }

  @override
  bool shouldRelayout(_Beside old) => old.anchor != anchor;
}

class _MenuCard extends ConsumerWidget {
  const _MenuCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SidebarLook.of(context);
    final mode = ref.watch(captureProvider.select((s) => s.mode));
    final area =
        ref.watch(captureProvider.select((s) => s.area)) ??
        ref.watch<CaptureArea>(captureDefaultAreaProvider(mode));
    final recorder = ref.watch(captureProgramsProvider).value?.recorder ?? true;
    final quiet = TextStyle(fontSize: 12, color: look.colors.onSurfaceVariant);
    return FocusScope(
      autofocus: true,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Capture options',
        child: Container(
          width: 280,
          constraints: const BoxConstraints(minHeight: 202),
          decoration: SmoothBox(
            color: look.colors.surfaceContainerLow,
            border: Border.all(
              color: context.shellColors.hairline,
              width: look.pixel,
            ),
            borderRadius: look.radius(17),
          ),
          padding: const EdgeInsets.all(8),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CaptureChoices(
                  labels: const ['Screenshot', 'Record'],
                  selected: mode.index,
                  unavailable: {if (!recorder) 1: noRecording},
                  onSelected: (i) => ref
                      .read(captureProvider.notifier)
                      .chooseMode(CaptureMode.values[i]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  child: Text('Capture area', style: quiet),
                ),
                CaptureChoices(
                  labels: [for (final a in CaptureArea.values) a.label],
                  selected: area.index,
                  autofocus: true,
                  onSelected: (i) => ref
                      .read(captureProvider.notifier)
                      .choose(CaptureArea.values[i]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      if (!recorder) Text(noRecording, style: quiet),
                      Text('Enter to choose · Esc to close', style: quiet),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
