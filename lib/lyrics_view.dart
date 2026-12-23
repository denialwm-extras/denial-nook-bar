// SPDX-License-Identifier: GPL-3.0-only
/// Lyrics that follow the music: the sung word grows and glows.
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'look.dart';
import 'lyrics.dart';
import 'lyrics_scene.dart';
import 'smooth.dart';

/// How long after the last manual scroll the view follows the music again.
const lyricsResumeDelay = Duration(seconds: 4);

/// A row fades away over this distance as it leaves the area.
const _edge = 13.0;

/// Room around a word for its glow: three times the widest blur's sigma.
const _margin = 34.0;

/// Glows kept as images. More than are ever seen at once.
const _maximumGlows = 32;

/// The opacities and the glow of the letters, for one theme.
@immutable
class LyricsColors {
  const LyricsColors({
    required this.text,
    required this.other,
    required this.unsung,
    required this.glow,
    required this.veil,
    required this.strength,
  });

  factory LyricsColors.of(SidebarLook look) {
    final colors = look.colors;
    final card = colors.surfaceContainerLow;
    final dark = colors.brightness == Brightness.dark;
    final color = contrast(colors.primary, card) >= 1.5
        ? colors.primary
        : look.accent;
    Shadow shadow(double radius, [double opacity = 1]) => Shadow(
      blurRadius: radius,
      color: color.withValues(alpha: opacity),
    );
    var share = 0.5;
    if (dark) {
      // White letters over a bright glow are hard to read. Dim it until they
      // are not.
      while (share > 0.1 &&
          contrast(
                colors.onSurface,
                Color.alphaBlend(color.withValues(alpha: share), card),
              ) <
              7.4) {
        share -= 0.02;
      }
    }
    return LyricsColors(
      text: colors.onSurface,
      other: dark ? 0.50 : 0.55,
      unsung: dark ? 0.66 : 0.68,
      glow: dark
          ? [shadow(18), shadow(7, 0.5)]
          : contrast(color, card) >= 3
          // A dark glow on a light card looks like dirt.
          ? [shadow(12, 0.5)]
          : [shadow(14), shadow(9), shadow(9)],
      veil: card,
      strength: share / 0.5,
    );
  }

  final Color text;

  /// The opacity of a verse that is not the current one, and of a word of the
  /// current one that is still to come. The second is also that of every verse
  /// while a person scrolls.
  final double other, unsung;
  final List<Shadow> glow;

  /// Between the glow and the letters, so that they stay sharp.
  final Color veil;
  final double strength;

  @override
  bool operator ==(Object other) =>
      other is LyricsColors &&
      other.text == text &&
      other.other == this.other &&
      other.veil == veil &&
      other.strength == strength &&
      other.glow.length == glow.length &&
      other.glow.first == glow.first;
  @override
  int get hashCode => Object.hash(text, other, veil, strength, glow.first);
}

/// Follows [playback]. A frame clock runs only while something moves. Between
/// two words one timer waits for the next, and a pause stops both.
class LyricsViewport extends StatefulWidget {
  const LyricsViewport({
    super.key,
    required this.lines,
    required this.playback,
    required this.area,
    this.wrap = 380,
    this.now = DateTime.now,
    this.onSeek,
  });
  final List<LyricLine> lines;
  final MprisPlaybackState playback;

  /// The height this is about to have, or has.
  final double area;

  /// The width at which rows break.
  final double wrap;
  final DateTime Function() now;

  /// A press on a verse, with the time it begins. Null when the player cannot
  /// seek.
  final ValueChanged<Duration>? onSeek;
  @override
  State<LyricsViewport> createState() => _LyricsViewportState();
}

class _LyricsViewportState extends State<LyricsViewport>
    with TickerProviderStateMixin {
  /// 1 while music plays. A pause lets the glow and the growth go.
  late final alive = AnimationController(
    vsync: this,
    value: widget.playback.playing ? 1 : 0,
  );

  /// 1 while the list follows the music, 0 while a person scrolls it.
  late final follow = AnimationController(vsync: this, value: 1);
  late final clock = createTicker((_) => synchronize());
  final position = ValueNotifier<Instant>(0);
  final manual = ValueNotifier<double>(0);
  bool following = true;
  Timer? wake;
  Timer? resume;
  LyricsPainter? painter;
  bool visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    prepare();
    synchronize();
  }

  @override
  void didUpdateWidget(covariant LyricsViewport old) {
    super.didUpdateWidget(old);
    prepare();
    if (old.playback.playing != widget.playback.playing) {
      alive.animateTo(
        widget.playback.playing ? 1 : 0,
        duration: motion(context, 240),
        curve: Curves.easeInOutCubic,
      );
    }
    synchronize();
  }

  @override
  void dispose() {
    wake?.cancel();
    resume?.cancel();
    clock.dispose();
    alive.dispose();
    follow.dispose();
    position.dispose();
    manual.dispose();
    painter?.release();
    super.dispose();
  }

  /// Lays the song out again only when something that shapes it has changed.
  void prepare() {
    final look = SidebarLook.of(context);
    final colors = LyricsColors.of(look);
    final small = widget.area < 60;
    final textScale = small
        ? 1.0
        : (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(1.0, 1.4);
    final style = DefaultTextStyle.of(context).style;
    final reduced = liquidMotionReducedOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final old = painter;
    final same =
        old != null &&
        identical(old.scene.lines, widget.lines) &&
        old.scene.area == widget.area &&
        old.scene.wrap == widget.wrap &&
        old.scene.textScale == textScale &&
        old.scene.style.fontFamily == style.fontFamily &&
        old.scene.reduced == reduced;
    if (same && old.colors == colors && old.ratio == ratio) return;
    old?.release();
    painter = LyricsPainter(
      scene: same
          ? old.scene
          : LyricsScene(
              lines: widget.lines,
              area: widget.area,
              wrap: widget.wrap,
              style: TextStyle(
                fontFamily: style.fontFamily,
                fontFamilyFallback: style.fontFamilyFallback,
              ),
              textScale: textScale,
              reduced: reduced,
            ),
      colors: colors,
      ratio: ratio,
      position: position,
      alive: alive,
      follow: follow,
      manual: manual,
    );
  }

  /// Reads the position and decides when to read it next.
  void synchronize() {
    wake?.cancel();
    wake = null;
    final playback = widget.playback;
    final now = playback.positionAt(widget.now());
    position.value = now.inMicroseconds / 1000;
    final next =
        visible &&
            playback.playing &&
            playback.length > Duration.zero &&
            now < playback.length
        ? painter!.scene.nextMove(position.value)
        : null;
    if (next != null && next <= position.value) {
      if (!clock.isActive) clock.start();
      return;
    }
    clock.stop();
    if (next == null || next > playback.length.inMilliseconds) return;
    // Timers count whole milliseconds, so round up: never early.
    wake = Timer(
      Duration(milliseconds: (next - position.value).ceil()),
      synchronize,
    );
  }

  void scroll(double by) {
    resume?.cancel();
    final last = painter!.scene.items.last.top;
    if (following) {
      manual.value = painter!.offset;
      follow.value = 0;
      setState(() => following = false);
    }
    manual.value = (manual.value + by).clamp(0, last);
    resume = Timer(lyricsResumeDelay, followAgain);
  }

  void followAgain() {
    resume?.cancel();
    if (following) return;
    setState(() => following = true);
    follow.animateTo(
      1,
      duration: motion(context, 300),
      curve: Motion.md3EmphasizedDecelerate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final painter = this.painter!;
    final button = min(36.0, widget.area);
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            container: true,
            // Read only when asked for: a line that changes is not announced.
            label: 'Lyrics',
            value: widget.lines.map((line) => line.text).join('\n'),
            child: MouseRegion(
              cursor: widget.onSeek == null
                  ? MouseCursor.defer
                  : SystemMouseCursors.click,
              child: Listener(
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent) return;
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (_) => scroll(event.scrollDelta.dy),
                  );
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onVerticalDragUpdate: (d) => scroll(-d.delta.dy),
                  onTapUp: widget.onSeek == null
                      ? null
                      : (d) {
                          final line = painter.lineAt(d.localPosition.dy);
                          if (line == null) return;
                          widget.onSeek!(line.time);
                          followAgain();
                        },
                  child: RepaintBoundary(child: CustomPaint(painter: painter)),
                ),
              ),
            ),
          ),
        ),
        if (!following)
          Positioned(
            right: 0,
            bottom: 0,
            child: RoundButton(
              Icons.vertical_align_center,
              'Follow lyrics',
              followAgain,
              size: button,
              color: SidebarLook.of(context).item,
            ),
          ),
      ],
    );
  }
}

/// Paints all glows, then all letters, so that no glow covers a neighbour.
class LyricsPainter extends CustomPainter {
  LyricsPainter({
    required this.scene,
    required this.colors,
    required this.ratio,
    required this.position,
    required this.alive,
    required this.follow,
    required this.manual,
  }) : super(repaint: Listenable.merge([position, alive, follow, manual]));
  final LyricsScene scene;
  final LyricsColors colors;
  final double ratio;
  final ValueNotifier<Instant> position;
  final Animation<double> alive, follow;
  final ValueNotifier<double> manual;

  final _letters = <SceneText, ({int level, ui.Paragraph paragraph})>{};
  final _glows = <Object, ui.Image>{};

  /// How far the list has moved up, by the music or by a person.
  double get offset => ui.lerpDouble(
    manual.value,
    scene.offsetAt(position.value),
    follow.value,
  )!;

  LyricLine? lineAt(double y) {
    final at = y - scene.anchor + offset;
    for (final i in scene.between(at, at + 0.01)) {
      final item = scene.items[i];
      if (at >= item.top && at <= item.top + item.height) return item.line;
    }
    return null;
  }

  /// Every piece in sight with its verse's share, its growth and its glow.
  Iterable<
    ({
      SceneItem item,
      ScenePiece piece,
      double y,
      double opacity,
      double scale,
      double rise,
      double glow,
    })
  >
  visible(double height) sync* {
    final now = position.value;
    final top = scene.anchor - offset;
    final other = ui.lerpDouble(colors.unsung, colors.other, follow.value)!;
    for (final i in scene.between(-top, height - top)) {
      final item = scene.items[i];
      final active = scene.activity(i, now);
      for (final piece in item.pieces) {
        final y = top + item.top + piece.row * item.rowHeight;
        final outside = max(-y, y + item.rowHeight - height);
        if (outside >= item.rowHeight) continue;
        // Followed, a row fades before anything could cut it.
        final edge = outside <= 0
            ? 1.0
            : 1 - (outside / _edge).clamp(0.0, 1.0) * follow.value;
        if (edge <= 0) continue;
        final (:lit, :growth) = scene.pieceAt(piece, now);
        final grown = growth * active * alive.value * follow.value;
        yield (
          item: item,
          piece: piece,
          y: y,
          opacity:
              edge *
              ui.lerpDouble(
                other,
                ui.lerpDouble(colors.unsung, 1, lit),
                active,
              )!,
          scale: 1 + grown * _growthOf(item, piece),
          rise: item.byWord && !piece.dot && !scene.small ? 2 * grown : 0,
          glow:
              edge *
              grown *
              colors.strength *
              (piece.dot
                  ? 0.6
                  : !item.byWord
                  ? 0.8
                  : piece.long
                  ? 1
                  : 0.85),
        );
      }
    }
  }

  static double _growthOf(SceneItem item, ScenePiece piece) => piece.dot
      ? 0.25
      : !item.byWord
      ? 0.04
      : piece.long
      ? min(0.18, 10 / piece.width)
      : min(0.14, 8 / piece.width);

  @override
  void paint(Canvas canvas, Size size) {
    if (follow.value < 1) canvas.clipRect(Offset.zero & size);
    final pieces = visible(size.height).toList();
    void each(
      bool Function(double glow) wanted,
      void Function(SceneItem, ScenePiece, double opacity, double glow) draw,
    ) {
      for (final p in pieces) {
        if (!wanted(p.glow)) continue;
        canvas.save();
        if (p.scale == 1 && p.rise == 0) {
          canvas.translate(p.piece.x, p.y);
        } else {
          // A word grows from its middle, a verse from where it begins.
          final centre = Offset(
            p.item.byWord
                ? p.piece.x + p.piece.width / 2
                : p.item.rightToLeft
                ? lyricsInset + scene.wrap
                : lyricsInset,
            p.y +
                (p.item.byWord
                    ? p.item.rowHeight / 2
                    : (p.item.rows / 2 - p.piece.row) * p.item.rowHeight),
          );
          canvas
            ..translate(centre.dx, centre.dy - p.rise)
            ..scale(p.scale)
            ..translate(p.piece.x - centre.dx, p.y - centre.dy);
        }
        draw(p.item, p.piece, p.opacity, p.glow);
        canvas.restore();
      }
    }

    each((glow) => glow > 0.004, (item, piece, _, glow) {
      final image = _glow(item, piece);
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(
          -_margin,
          -_margin,
          image.width / ratio,
          image.height / ratio,
        ),
        Paint()
          ..filterQuality = FilterQuality.low
          ..color = Color.fromRGBO(0, 0, 0, glow.clamp(0, 1)),
      );
    });
    each((_) => true, (item, piece, opacity, _) {
      if (piece.dot) {
        paintSmooth(
          canvas,
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: _dot(item), radius: 5),
            const Radius.circular(5),
          ),
          colors.text.withValues(alpha: opacity),
          1 / ratio,
        );
        return;
      }
      for (final text in piece.texts) {
        canvas.drawParagraph(_letter(item, text, opacity), Offset(text.x, 0));
      }
    });
  }

  static Offset _dot(SceneItem item) => Offset(5, item.rowHeight / 2);

  /// The letters of a word at one of 64 opacities. Only a word that changes is
  /// built again.
  ui.Paragraph _letter(SceneItem item, SceneText text, double opacity) {
    final level = (opacity * 64).round();
    final kept = _letters[text];
    if (kept != null && kept.level == level) return kept.paragraph;
    kept?.paragraph.dispose();
    final paragraph = _paragraph(
      text,
      scene
          .styleOf(item)
          .copyWith(color: colors.text.withValues(alpha: level / 64)),
    );
    _letters[text] = (level: level, paragraph: paragraph);
    return paragraph;
  }

  static ui.Paragraph _paragraph(SceneText text, TextStyle style) {
    final builder =
        ui.ParagraphBuilder(
            style.getParagraphStyle(
              textDirection: TextDirection.ltr,
              maxLines: 1,
            ),
          )
          ..pushStyle(style.getTextStyle())
          ..addText(text.text);
    return builder.build()
      ..layout(ui.ParagraphConstraints(width: text.width.ceilToDouble() + 2));
  }

  /// The glow of a piece at full strength. The blur is computed once. From then
  /// on only its opacity and its size change.
  ui.Image _glow(SceneItem item, ScenePiece piece) {
    final Object key = piece.dot ? #dot : piece;
    final kept = _glows.remove(key);
    if (kept != null) return _glows[key] = kept;
    if (_glows.length >= _maximumGlows) {
      _glows.remove(_glows.keys.first)!.dispose();
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(ratio)
      ..translate(_margin, _margin);
    if (piece.dot) {
      for (final shadow in colors.glow) {
        canvas.drawCircle(_dot(item), 5, shadow.toPaint());
      }
    } else {
      final style = scene.styleOf(item).copyWith(color: Colors.transparent);
      for (final shadows in [
        colors.glow,
        List.filled(2, Shadow(blurRadius: 3, color: colors.veil)),
      ]) {
        for (final text in piece.texts) {
          final paragraph = _paragraph(text, style.copyWith(shadows: shadows));
          canvas.drawParagraph(paragraph, Offset(text.x, 0));
          paragraph.dispose();
        }
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      ((piece.width + 2 * _margin) * ratio).ceil(),
      ((item.rowHeight + 2 * _margin) * ratio).ceil(),
    );
    picture.dispose();
    return _glows[key] = image;
  }

  void release() {
    for (final kept in _letters.values) {
      kept.paragraph.dispose();
    }
    _letters.clear();
    for (final image in _glows.values) {
      image.dispose();
    }
    _glows.clear();
  }

  @override
  bool shouldRepaint(LyricsPainter old) => old != this;
}

/// Lyrics without times: text to scroll by hand.
class PlainLyrics extends StatelessWidget {
  const PlainLyrics(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: lyricsInset),
      children: [
        Text(
          'Not synced. Scroll to read.',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Text(
          text.trim(),
          style: const TextStyle(
            fontSize: 16,
            height: 24 / 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// Still bars where the verses will be. A quick answer never shows them.
class LyricsLoading extends StatefulWidget {
  const LyricsLoading({super.key, required this.area});
  final double area;
  @override
  State<LyricsLoading> createState() => _LyricsLoadingState();
}

class _LyricsLoadingState extends State<LyricsLoading> {
  bool shown = false;
  late final Timer wait;
  @override
  void initState() {
    super.initState();
    wait = Timer(
      const Duration(milliseconds: 200),
      () => setState(() => shown = true),
    );
  }

  @override
  void dispose() {
    wait.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Semantics(
      container: true,
      label: 'Loading lyrics',
      child: !shown
          ? const SizedBox.expand()
          : Stack(
              children: [
                for (final (i, width)
                    in (widget.area < 60 ? [220.0] : [260.0, 340.0, 200.0])
                        .indexed)
                  Positioned(
                    left: lyricsInset,
                    top: (widget.area < 60 ? 7 : 16) + 36.0 * i,
                    width: width,
                    height: 16,
                    child: DecoratedBox(
                      decoration: SmoothBox(
                        color: look.block,
                        borderRadius: look.radius(8),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
