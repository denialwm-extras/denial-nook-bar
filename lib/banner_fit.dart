// SPDX-License-Identifier: GPL-3.0-only
/// The second step of the picker: how the file fills the banner, shown on the
/// page's own header at its two heights.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner.dart';
import 'banner_media.dart';
import 'banner_picker.dart';
import 'banner_video.dart';
import 'controls.dart';
import 'look.dart';
import 'smooth.dart';

/// How much of a picture of [ratio] is cropped by a banner of [height], and on
/// which axis. Null when nothing is.
({Axis axis, double hidden})? bannerCrop(double ratio, double height) {
  final wide = height * ratio - bannerWidth;
  final tall = bannerWidth / ratio - height;
  return wide > 0.5
      ? (axis: Axis.horizontal, hidden: wide)
      : tall > 0.5
      ? (axis: Axis.vertical, hidden: tall)
      : null;
}

class BannerFitScreen extends ConsumerStatefulWidget {
  const BannerFitScreen({
    super.key,
    required this.asset,
    required this.choice,
    required this.saving,
    required this.header,
    required this.onChange,
    required this.onBack,
    required this.onCancel,
    required this.onUse,
    required this.onMissing,
    required this.onAnother,
  });
  final BannerAsset asset;
  final BannerChoice choice;
  final bool saving;
  final Widget Function(Widget banner, double height) header;
  final ValueChanged<BannerChoice> onChange;
  final VoidCallback onBack, onCancel, onMissing, onAnother;

  /// With the first frame of a video, which stays this screen's.
  final ValueChanged<ui.Image?> onUse;
  @override
  ConsumerState<BannerFitScreen> createState() => _BannerFitScreenState();
}

class _BannerFitScreenState extends ConsumerState<BannerFitScreen> {
  BannerDecoder? decoder;
  ui.Image? first;
  bool failed = false;

  bool get video => widget.asset.kind == BannerKind.video;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (video && decoder == null) {
      unawaited(open(MediaQuery.devicePixelRatioOf(context)));
    }
  }

  Future<void> open(double dpr) async {
    final own = decoder = ref.read(bannerDecoderProvider)();
    final asset = widget.asset;
    final size = FrameSize.cover(
      asset.width,
      asset.height,
      bannerWidth * dpr,
      bannerTall * dpr,
    );
    try {
      final image = await rgbaImage(await own.frame(asset.path, size), size);
      if (!mounted) return image.dispose();
      setState(() => first = image);
    } on BannerException catch (e) {
      problem(e.problem);
    } on Object {
      problem(BannerProblem.broken);
    }
  }

  void problem(BannerProblem value) {
    if (!mounted) return;
    value == BannerProblem.missing
        ? widget.onMissing()
        : setState(() => failed = true);
  }

  @override
  void dispose() {
    decoder?.close();
    first?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final choice = widget.choice, asset = widget.asset;
    if (failed) {
      return ScreenFrame(
        title: 'Fit banner',
        actions: [
          PillButton('Cancel', widget.onCancel),
          PillButton('Choose another', widget.onAnother, kind: PillKind.filled),
        ],
        child: BannerNote(
          Icons.error_outline,
          "Can't open ${fileName(asset.path)}. "
          'Your current banner did not change.',
          error: true,
        ),
      );
    }
    final opening = video && first == null;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final Widget previews;
    if (opening) {
      previews = _previews(
        context,
        (_) => ColoredBox(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: const Center(child: Icon(Icons.movie_outlined)),
        ),
        opening: true,
      );
    } else if (video) {
      // One reading process for both heights.
      previews = VideoFrames(
        path: asset.path,
        play: choice.play,
        pixels: const Size(bannerWidth, bannerTall) * dpr,
        first: first,
        onFailed: problem,
        builder: (context, frames) => _previews(
          context,
          (_) => _spaced(
            context,
            VideoPicture(
              frames: frames,
              choice: choice,
              otherwise: const SizedBox.expand(),
            ),
          ),
        ),
      );
    } else {
      previews = _previews(context, (_) => BannerImage(choice: choice));
    }
    final reduced = liquidMotionReducedOf(context);
    final still = reduced || asset.tooLarge;
    return ScreenFrame(
      title: 'Fit banner',
      leading: PillButton('Back', widget.onBack),
      actions: [
        PillButton('Cancel', widget.onCancel),
        PillButton(
          'Use banner',
          opening || widget.saving ? null : () => widget.onUse(first),
          kind: PillKind.filled,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedTabs(
            labels: const ['Fill', 'Fit', 'Stretch'],
            selected: choice.fit.index,
            onSelected: (i) =>
                widget.onChange(choice.copy(fit: BannerFit.values[i])),
          ),
          const SizedBox(height: 6),
          _Quiet(switch (choice.fit) {
            BannerFit.fill => 'Fills the banner and crops the rest.',
            BannerFit.fit =>
              'Shows the whole picture. Empty space uses the theme color.',
            BannerFit.stretch =>
              'Stretches the picture to the banner. It may look distorted.',
          }),
          const SizedBox(height: 10),
          previews,
          if (asset.moves) ...[
            const SizedBox(height: 12),
            SwitchRow(
              label: video ? 'Play video' : 'Play animation',
              detail: asset.tooLarge
                  ? 'Too large to animate. Shows the first frame.'
                  : reduced
                  ? 'Off while Reduce motion is on in Denial'
                  : video
                  ? 'Loops without sound, only while the sidebar is open'
                  : 'Only while the sidebar is open',
              color: SidebarLook.of(context).block,
              value: !still && choice.play,
              onChanged: still
                  ? null
                  : (v) => widget.onChange(choice.copy(play: v)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _spaced(BuildContext context, Widget child) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.secondaryContainer),
      child,
    ],
  );

  Widget _previews(
    BuildContext context,
    Widget Function(double height) banner, {
    bool opening = false,
  }) {
    final asset = widget.asset, choice = widget.choice;
    final ratio = asset.width / asset.height;
    final fills = choice.fit == BannerFit.fill && !opening;
    final tall = fills ? bannerCrop(ratio, bannerTall) : null;
    // The short one moves with the tall one, unless only it can be moved or it
    // is cropped on the other axis.
    var short = fills ? bannerCrop(ratio, bannerShort) : null;
    if (short?.axis == tall?.axis) short = null;
    final still = opening
        ? 'Opening video...'
        : switch (choice.fit) {
            BannerFit.fit => 'Always centered',
            _ => 'No position to adjust',
          };
    Widget preview(double height, ({Axis axis, double hidden})? crop) =>
        BannerPosition(
          crop: crop,
          choice: choice,
          what: video ? 'video' : 'picture',
          height: height,
          onChange: widget.onChange,
          child: widget.header(banner(height), height),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        preview(bannerTall, tall),
        if (tall == null && short == null || opening)
          Row(
            children: [
              Expanded(child: _Quiet(still)),
              if (opening) const PillButton('Center', null),
            ],
          ),
        const SizedBox(height: 10),
        const _Quiet('When the screen is short'),
        const SizedBox(height: 6),
        preview(bannerShort, short),
      ],
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A small header whose banner moves by mouse, touch or key when [crop] hides
/// something, with the words for it below.
class BannerPosition extends StatefulWidget {
  const BannerPosition({
    super.key,
    required this.crop,
    required this.choice,
    required this.what,
    required this.height,
    required this.onChange,
    required this.child,
  });
  final ({Axis axis, double hidden})? crop;
  final BannerChoice choice;
  final String what;
  final double height;
  final ValueChanged<BannerChoice> onChange;
  final Widget child;
  @override
  State<BannerPosition> createState() => _BannerPositionState();
}

class _BannerPositionState extends State<BannerPosition> {
  bool focused = false;

  bool get wide => widget.crop!.axis == Axis.horizontal;

  /// Several events can come before the next frame brings the new choice.
  double? newest;
  double get part => newest ?? (wide ? widget.choice.x : widget.choice.y);

  @override
  void didUpdateWidget(BannerPosition old) {
    super.didUpdateWidget(old);
    newest = null;
  }

  void to(double value) {
    // Whole steps, without what adding up fractions leaves behind.
    final v = newest = (value.clamp(0.0, 1.0) * 10000).round() / 10000;
    widget.onChange(wide ? widget.choice.copy(x: v) : widget.choice.copy(y: v));
  }

  String words(double value) =>
      'Position ${(value.clamp(0.0, 1.0) * 100).round()}% from the '
      '${wide ? 'left' : 'top'}';

  void drag(DragUpdateDetails details) =>
      to(part - details.primaryDelta! / widget.crop!.hidden);

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (widget.crop == null || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final step = HardwareKeyboard.instance.isShiftPressed ? 0.1 : 0.02;
    final pressed = event.logicalKey;
    if (pressed == LogicalKeyboardKey.home) {
      to(0);
    } else if (pressed == LogicalKeyboardKey.end) {
      to(1);
    } else if (pressed ==
        (wide ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp)) {
      to(part - step);
    } else if (pressed ==
        (wide ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowDown)) {
      to(part + step);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final movable = widget.crop != null;
    Widget preview(bool ring) => Stack(
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: widget.child)),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: SmoothBox(
                border: Border.all(
                  color: ring
                      ? look.colors.onSurface
                      : look.colors.outlineVariant,
                  width: ring ? 2 : 1,
                ),
                borderRadius: look.radius(17),
              ),
            ),
          ),
        ),
        if (movable)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: widget.height,
            child: MouseRegion(
              cursor: wide
                  ? SystemMouseCursors.resizeLeftRight
                  : SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragUpdate: wide ? drag : null,
                onVerticalDragUpdate: wide ? null : drag,
                child: Center(
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: SmoothBox(
                      color: look.colors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      wide ? Icons.swap_horiz : Icons.swap_vert,
                      size: 20,
                      color: look.colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final figure = FittedBox(
      child: SizedBox(
        width: bannerWidth,
        child: movable
            ? Semantics(
                container: true,
                slider: true,
                label: 'Banner position',
                value: words(part),
                increasedValue: words(part + 0.02),
                decreasedValue: words(part - 0.02),
                onIncrease: () => to(part + 0.02),
                onDecrease: () => to(part - 0.02),
                child: Focus(
                  onFocusChange: (v) => setState(() => focused = v),
                  onKeyEvent: key,
                  child: ValueListenableBuilder(
                    valueListenable: keyboardNavigation,
                    builder: (_, keys, _) => preview(focused && keys),
                  ),
                ),
              )
            : preview(false),
      ),
    );
    if (!movable) return figure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        figure,
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: _Quiet(
                  part == 0.5 && !focused
                      ? 'Drag the ${widget.what} '
                            '${wide ? 'left or right' : 'up or down'}'
                      : words(part),
                ),
              ),
            ),
            PillButton('Center', () => to(0.5)),
          ],
        ),
      ],
    );
  }
}
