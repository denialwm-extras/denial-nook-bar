// SPDX-License-Identifier: GPL-3.0-only
/// The player at the bottom of the page, with the lyrics of its song.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart'
    show MediaCommands, ShellServices;
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'look.dart';
import 'lyrics.dart';
import 'lyrics_view.dart';
import 'media_position.dart';
import 'options.dart';
import 'player_choice.dart';
import 'smooth.dart';

/// The clock that playback positions are measured against.
final mediaClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// One client for the session, so that opening the sidebar again does not ask
/// for the same song again.
final lyricsClientProvider = Provider<LyricsClient>((ref) {
  final client = LyricsClient();
  ref.onDispose(client.cancel);
  return client;
});

/// What the lyrics area has to show.
enum LyricsPhase {
  /// The player is not Spotify: no area, no button and no request.
  hidden,

  /// Not allowed yet. This is the default.
  off,
  loading,
  ready,
  none,
  failed,
}

/// The player in use and the lyrics of its song. It lives as long as the page,
/// so nothing here runs while the sidebar is closed.
class PlayerModel extends Signal {
  PlayerModel(this.ref, this.services, this.client, {required this.onError})
    : now = ref.read(mediaClockProvider),
      choice = ref.read(playerChoiceProvider) {
    hold.addListener(_moved);
    ref.listenManual(
      services.mediaPlayers,
      (_, next) => _players(next.value),
      fireImmediately: true,
    );
    ref.listenManual(
      shellSettingsProvider.select(onlineLyrics.read),
      (_, next) => _allow(next),
      fireImmediately: true,
    );
    ref.listenManual(
      services.media,
      (_, next) => _report(next.value),
      fireImmediately: true,
    );
  }
  final WidgetRef ref;
  final ShellServices services;
  final LyricsClient client;
  final ValueChanged<String> onError;
  final DateTime Function() now;
  final PlayerChoice choice;
  final hold = SeekHold();

  /// Changes with every second the bar has to show, and with every gesture.
  final time = Signal();

  MprisPlaybackState? _latest;
  List<MprisPlaybackState> players = const [];
  bool consent = false;
  LyricsPhase phase = LyricsPhase.hidden;

  /// The phase the height is taken from. A song that loads keeps the height of
  /// the one before it.
  LyricsPhase settled = LyricsPhase.hidden;
  Lyrics? lyrics;
  Object? _asked;
  Timer? _tick;
  Timer? _reread;
  bool _endReread = false;

  MprisPlaybackState? get media =>
      (_latest?.available ?? false) ? _latest : null;

  /// 0 to 1: where the bar is.
  double get fraction {
    final media = this.media;
    if (media == null || media.length <= Duration.zero) return 0;
    return hold.held ??
        (media.positionAt(now()).inMicroseconds / media.length.inMicroseconds)
            .clamp(0, 1);
  }

  Future<void> perform(
    Future<void> Function(MediaCommands commands) action,
  ) async {
    if (_disposed) return;
    try {
      await action(ref.read(services.mediaCommands));
    } catch (_) {
      if (!_disposed) onError('The player did not respond.');
    }
  }

  void _moved() {
    time.notify();
    _schedule();
  }

  /// A list that is still loading is not an empty one. The choice is sent
  /// after this frame's providers have settled.
  void _players(List<MprisPlaybackState>? next) {
    if (next == null) return;
    players = next;
    final service = choice.prefer(next);
    if (service != null) scheduleMicrotask(() => _choose(service));
    notify();
  }

  void pick(String service) {
    choice.pick(service);
    _choose(service);
  }

  void _choose(String service) =>
      perform((commands) => commands.choosePlayer(service));

  void _allow(bool next) {
    consent = next;
    _lookUp();
  }

  void allow(bool next) => onlineLyrics.save(ref, next);

  void _report(MprisPlaybackState? next) {
    final previous = _latest;
    _latest = next;
    hold.observe(next);
    if (next != null && next.position < next.length - seekEndGuard) {
      _endReread = false;
    }
    if (previous != null &&
        next != null &&
        previous.available &&
        trackIdentity(previous) != trackIdentity(next)) {
      _readAgain();
    }
    _lookUp();
    _schedule();
  }

  /// The host carries the old position into a new track, and hears of a repeat
  /// or a seek only from players that announce it. Choosing the chosen player again makes
  /// it read the position and changes nothing else. A player this plugin did
  /// not choose is left alone: that would pin it.
  void _readAgain() {
    _reread?.cancel();
    _reread = Timer(rereadDelay, () {
      final service = _latest?.serviceName;
      if (service != null && service == choice.chosen) _choose(service);
    });
  }

  /// Waits for the next second to show, only while the track plays.
  void _schedule() {
    _tick?.cancel();
    _tick = null;
    final playback = media;
    if (playback == null ||
        hold.held != null ||
        !playback.playing ||
        playback.length <= Duration.zero) {
      return;
    }
    final position = playback.positionAt(now());
    if (position >= playback.length) {
      if (!_endReread) {
        _endReread = true;
        _readAgain();
      }
      return;
    }
    final second = Duration(
      milliseconds: 1005 - position.inMilliseconds % 1000,
    );
    final left = playback.length - position + const Duration(milliseconds: 1);
    _tick = Timer(second < left ? second : left, () {
      time.notify();
      _schedule();
    });
  }

  /// Ends a gesture on the bar with the one seek it asks for.
  void release() {
    final target = switch (media) {
      final media? => hold.release(media),
      null => null,
    };
    if (target == null) return;
    perform((commands) => commands.seek(target));
    // Spotify moves but stays silent when asked for the same place twice, such
    // as the start of a track, so the position is not left to its report.
    _readAgain();
  }

  void seekTo(double fraction) {
    final media = this.media;
    if (media == null || !media.seekable) return;
    hold.start(media, fraction);
    release();
  }

  /// Asks once for every song of Spotify, and forgets the answer to any other.
  void _lookUp() {
    final media = this.media;
    if (media == null || !isSpotify(media)) {
      client.cancel();
      _asked = null;
      _show(LyricsPhase.hidden);
      return;
    }
    final wanted = (
      consent: consent,
      service: media.serviceName,
      track: media.trackId,
      title: media.title,
      artist: media.artistLabel,
      album: media.album,
      length: media.length,
    );
    if (_asked == wanted) {
      notify();
      return;
    }
    _asked = wanted;
    if (!consent) {
      client.cancel();
      _show(LyricsPhase.off);
      return;
    }
    _show(LyricsPhase.loading);
    client
        .fetch(
          consent: consent,
          title: media.title,
          artist: media.artistLabel,
          album: media.album,
          seconds: media.length.inSeconds,
        )
        .then((found) {
          if (_disposed || _asked != wanted) return;
          final empty =
              found == null ||
              !found.instrumental &&
                  found.lines.isEmpty &&
                  found.plain.trim().isEmpty;
          _show(
            empty || found.instrumental ? LyricsPhase.none : LyricsPhase.ready,
            found,
          );
        })
        .catchError((_) {
          if (!_disposed && _asked == wanted) _show(LyricsPhase.failed);
        });
  }

  void retry() {
    _asked = null;
    _lookUp();
  }

  void _show(LyricsPhase next, [Lyrics? found]) {
    phase = next;
    lyrics = found;
    if (next != LyricsPhase.loading ||
        settled == LyricsPhase.hidden ||
        settled == LyricsPhase.off) {
      settled = next;
    }
    notify();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _reread?.cancel();
    hold.dispose();
    time.dispose();
    client.cancel();
    super.dispose();
  }
}

/// Says that something changed, and nothing about what.
class Signal extends ChangeNotifier {
  bool _disposed = false;

  /// A provider may answer while the page is being built. Listeners that build
  /// again have to wait until that is over.
  void notify() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Heights of the player, with the text size the user has.
class PlayerSizes {
  PlayerSizes(double Function(double) scale)
    : head = max(48, (scale(17) * 1.3 + scale(13) * 1.35).ceilToDouble() + 1),
      small = max(30, scale(13) * 1.35 + 2),
      short = max(44, scale(14) * 1.4 + 8),
      invitation = max(
        60,
        (1.75 * scale(13) / 13).ceil() * scale(13) * 1.35 + 8,
      ),
      empty = max(60, scale(14) * 1.35 + scale(12) * 1.35 + 16);
  final double head, small, short, invitation, empty;

  /// The card without lyrics, or without a player at all.
  double card(PlayerModel model) =>
      model.media == null ? empty : 20 + head + 8 + 44;

  /// The room the lyrics want.
  double lyrics(LyricsPhase phase) => switch (phase) {
    LyricsPhase.hidden => 0,
    LyricsPhase.off => invitation,
    LyricsPhase.none || LyricsPhase.failed => short,
    LyricsPhase.loading || LyricsPhase.ready => 128,
  };
}

class PlayerCard extends StatelessWidget {
  const PlayerCard({
    super.key,
    required this.model,
    required this.sizes,
    required this.area,
    required this.onPlayers,
    required this.onPreferences,
  });
  final PlayerModel model;
  final PlayerSizes sizes;

  /// The height of the lyrics once any change of it is over. 0 for none.
  final double area;
  final VoidCallback onPlayers;

  /// Opens the page that says what online lyrics send.
  final VoidCallback onPreferences;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final media = model.media;
      if (media == null) return const SidebarCard(child: _Nothing());
      final lyrics = _LyricsArea(this);
      return SidebarCard(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            SizedBox(
              height: sizes.head,
              child: Row(
                children: [
                  _Cover(media.artUrl),
                  const SizedBox(width: 10),
                  Expanded(child: _Names(media)),
                  if (model.players.length > 1)
                    RoundButton(Icons.swap_horiz, 'Switch player', onPlayers),
                  if (model.phase != LyricsPhase.hidden) button(context),
                ],
              ),
            ),
            Expanded(
              child: area <= 0
                  ? const SizedBox.shrink()
                  : LayoutBuilder(
                      builder: (context, bounds) => ClipRect(
                        // Only a height transition clips. At rest the glow may
                        // extend beyond the text area; manual scrolling clips
                        // inside LyricsPainter instead.
                        clipBehavior: bounds.maxHeight + 0.01 < area + 6
                            ? Clip.hardEdge
                            : Clip.none,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: area + 6,
                          maxHeight: area + 6,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: lyrics,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            SizedBox(height: 44, child: _Controls(model, media)),
          ],
        ),
      );
    },
  );

  Widget button(BuildContext context) {
    final look = SidebarLook.of(context);
    final on = model.consent;
    // Lyrics are only turned on next to what they send.
    final explained = on || area >= sizes.invitation;
    return RoundButton(
      Icons.lyrics_outlined,
      'Online lyrics',
      explained ? () => model.allow(!on) : onPreferences,
      toggled: on,
      color: on ? look.accent : null,
      foreground: on ? look.onAccent : null,
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        const SizedBox(width: 10),
        Icon(Icons.music_off_outlined, size: 20, color: colors.onSurface),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EllipsisText(
                'Nothing playing',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              EllipsisText(
                'Start a song in any app',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Names extends StatelessWidget {
  const _Names(this.media);
  final MprisPlaybackState media;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      EllipsisText(
        media.title.isEmpty ? media.identity : media.title,
        style: const TextStyle(
          fontSize: 17,
          height: 1.3,
          fontWeight: FontWeight.w500,
        ),
      ),
      if (media.artistLabel.isNotEmpty)
        EllipsisText(
          media.artistLabel,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.url);
  final String url;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final uri = Uri.tryParse(url);
    final none = ColoredBox(
      color: look.block,
      child: Icon(Icons.album, size: 24, color: look.colors.onSurfaceVariant),
    );
    final pixels = (48 * MediaQuery.devicePixelRatioOf(context)).ceil();
    ImageProvider? image;
    if (uri != null && uri.scheme == 'file') {
      try {
        image = FileImage(File(uri.toFilePath()));
      } on UnsupportedError {
        // A file on another computer.
      }
    } else if (uri != null && uri.scheme == 'https') {
      image = NetworkImage(url);
    }
    return SmoothClip(
      radius: look.radius(10),
      child: SizedBox.square(
        dimension: 48,
        child: image == null
            ? none
            : Image(
                image: ResizeImage(
                  image,
                  width: pixels,
                  height: pixels,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => none,
              ),
      ),
    );
  }
}

/// The lyrics, or why there are none.
class _LyricsArea extends StatelessWidget {
  const _LyricsArea(this.card);
  final PlayerCard card;

  Widget row(BuildContext context, String text, [Widget? action]) => Row(
    children: [
      const SizedBox(width: 4),
      Expanded(
        child: Text(
          text,
          maxLines: max(1, card.area ~/ 18),
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      if (action != null) ...[const SizedBox(width: 8), action],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final PlayerCard(:model, :area, :sizes) = card;
    final button = min(36.0, area);
    switch (model.phase) {
      case LyricsPhase.hidden:
        return const SizedBox.shrink();
      case LyricsPhase.off when area < sizes.invitation:
        return row(
          context,
          'Lyrics are off',
          PillButton('Set up', card.onPreferences, height: button),
        );
      case LyricsPhase.off:
        return row(
          context,
          'Show lyrics? Title, artist, album and length are sent to LRCLIB.',
          PillButton(
            'Turn on',
            () => model.allow(true),
            kind: PillKind.filled,
            height: button,
          ),
        );
      case LyricsPhase.loading:
        return LyricsLoading(area: area);
      case LyricsPhase.failed:
        return row(
          context,
          'Could not reach LRCLIB',
          PillButton('Retry', model.retry, height: button),
        );
      case LyricsPhase.none:
        return row(
          context,
          model.lyrics?.instrumental ?? false
              ? 'This song is instrumental'
              : 'No lyrics found for this song',
        );
      case LyricsPhase.ready:
        final lyrics = model.lyrics!;
        final media = model.media!;
        if (lyrics.lines.isEmpty) {
          return PlainLyrics(key: ObjectKey(lyrics), lyrics.plain);
        }
        return LayoutBuilder(
          builder: (context, bounds) => LyricsViewport(
            key: ObjectKey(lyrics),
            lines: lyrics.lines,
            playback: media,
            area: area,
            // Only a very narrow monitor has less room than this.
            wrap: min(380, max(40, bounds.maxWidth - 24)),
            now: model.now,
            onSeek: media.seekable
                ? (time) => model.seekTo(
                    time.inMicroseconds / media.length.inMicroseconds,
                  )
                : null,
          ),
        );
    }
  }
}

class _Controls extends StatelessWidget {
  const _Controls(this.model, this.media);
  final PlayerModel model;
  final MprisPlaybackState media;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final playing = media.playing;
    return Row(
      children: [
        RoundButton(
          Icons.skip_previous,
          'Previous',
          media.canGoPrevious ? () => model.perform((c) => c.previous()) : null,
        ),
        const SizedBox(width: 4),
        SizedBox.square(
          dimension: 44,
          child: Pressable(
            label: playing ? 'Pause' : 'Play',
            tooltip: playing ? 'Pause' : 'Play',
            onTap: (playing ? media.canPause : media.canPlay)
                ? () => model.perform((c) => c.playPause())
                : null,
            radius: playing ? 16 : 22,
            color: playing ? look.accent : look.colors.secondaryContainer,
            foreground: playing
                ? look.onAccent
                : look.colors.onSecondaryContainer,
            child: Center(
              child: Icon(playing ? Icons.pause : Icons.play_arrow, size: 24),
            ),
          ),
        ),
        const SizedBox(width: 4),
        RoundButton(
          Icons.skip_next,
          'Next',
          media.canGoNext ? () => model.perform((c) => c.next()) : null,
        ),
        const SizedBox(width: 8),
        if (media.length > Duration.zero)
          Expanded(
            child: SizedBox(
              height: 44,
              child: RepaintBoundary(
                child: PositionBar(model: model, media: media),
              ),
            ),
          ),
      ],
    );
  }
}

String playTime(Duration time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final minutes = time.inMinutes, seconds = two(time.inSeconds % 60);
  return minutes < 60
      ? '$minutes:$seconds'
      : '${time.inHours}:${two(minutes % 60)}:$seconds';
}

/// The time, the bar and the length. Moving shows, letting go seeks: one
/// request per gesture.
class PositionBar extends StatefulWidget {
  const PositionBar({super.key, required this.model, required this.media});
  final PlayerModel model;
  final MprisPlaybackState media;
  @override
  State<PositionBar> createState() => _PositionBarState();
}

class _PositionBarState extends State<PositionBar> {
  bool focused = false;
  double width = 1;

  double at(double x) => (x / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Inside, so that a second that passes lays out this bar and not the page.
    builder: (context, bounds) => ListenableBuilder(
      listenable: widget.model.time,
      builder: (context, _) => bar(context, bounds),
    ),
  );

  Widget bar(BuildContext context, BoxConstraints bounds) {
    final PositionBar(:model, :media) = widget;
    final look = SidebarLook.of(context);
    final fraction = model.fraction;
    final shown = media.length * fraction;
    final enabled = media.seekable;
    final style = TextStyle(
      fontSize: 12,
      color: look.colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget track = CustomPaint(
      painter: _BarPainter(
        fraction: fraction,
        color: look.accent,
        rest: look.colors.onSurfaceVariant.withValues(alpha: 0.4),
        ring: focused && keyboardNavigation.value
            ? look.colors.onSurface
            : null,
        handle: enabled,
        pixel: look.pixel,
      ),
      child: const SizedBox(height: 36, width: double.infinity),
    );
    void step(double by) => model.seekTo((fraction + by).clamp(0, 1));
    if (enabled) {
      // Capture the paint before wrapping it. The builder runs later, after
      // track has become the entire control. Capturing track itself recurses.
      final paintedTrack = track;
      track = LayoutBuilder(
        builder: (context, bounds) {
          width = bounds.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: (d) => model.seekTo(at(d.localPosition.dx)),
            onHorizontalDragStart: (d) =>
                model.hold.start(media, at(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                model.hold.move(at(d.localPosition.dx)),
            onHorizontalDragEnd: (_) => model.release(),
            onHorizontalDragCancel: model.hold.cancel,
            child: paintedTrack,
          );
        },
      );
    }
    track = Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: 'Position',
      value: '${playTime(shown)} of ${playTime(media.length)}',
      increasedValue: enabled
          ? playTime(media.length * min(1, fraction + 0.05))
          : null,
      decreasedValue: enabled
          ? playTime(media.length * max(0, fraction - 0.05))
          : null,
      onIncrease: enabled ? () => step(0.05) : null,
      onDecrease: enabled ? () => step(-0.05) : null,
      child: FocusableActionDetector(
        enabled: enabled,
        includeFocusSemantics: false,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: (v) => setState(() => focused = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight): _Step(0.05),
          SingleActivator(LogicalKeyboardKey.arrowUp): _Step(0.05),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _Step(-0.05),
          SingleActivator(LogicalKeyboardKey.arrowDown): _Step(-0.05),
          SingleActivator(LogicalKeyboardKey.pageUp): _Step(0.1),
          SingleActivator(LogicalKeyboardKey.pageDown): _Step(-0.1),
          SingleActivator(LogicalKeyboardKey.home): _Step(-1),
          SingleActivator(LogicalKeyboardKey.end): _Step(1),
        },
        actions: {
          _Step: CallbackAction<_Step>(onInvoke: (key) => step(key.by)),
        },
        child: track,
      ),
    );
    // With large text the bar comes first and the length goes.
    final texts = MediaQuery.textScalerOf(context).scale(12) * 3;
    return Row(
      spacing: 8,
      children: [
        ExcludeSemantics(child: Text(playTime(shown), style: style)),
        Expanded(child: track),
        if (bounds.maxWidth > 2 * texts + 100)
          ExcludeSemantics(child: Text(playTime(media.length), style: style)),
      ],
    );
  }
}

class _Step extends Intent {
  const _Step(this.by);
  final double by;
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.fraction,
    required this.color,
    required this.rest,
    required this.ring,
    required this.handle,
    required this.pixel,
  });
  final double fraction;
  final Color color, rest;
  final Color? ring;

  /// Only when the player can seek.
  final bool handle;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    void line(double from, double to, Color color) {
      if (to <= from) return;
      paintSmooth(
        canvas,
        RRect.fromLTRBR(
          from,
          middle - 2,
          to,
          middle + 2,
          const Radius.circular(2),
        ),
        color,
        pixel,
      );
    }

    if (!handle) {
      line(0, size.width, rest);
      line(0, size.width * fraction, color);
      return;
    }
    final x = 2 + (size.width - 4) * fraction;
    line(0, x - 6, color);
    line(x + 6, size.width, rest);
    paintSmooth(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, middle), width: 4, height: 20),
        const Radius.circular(2),
      ),
      color,
      pixel,
    );
    if (ring case final ring?) {
      paintSmoothBorder(
        canvas,
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(9)),
        2,
        ring,
        pixel,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.rest != rest ||
      old.ring != ring ||
      old.handle != handle ||
      old.pixel != pixel;
}

/// Every open player, to pick the one that is shown and controlled.
class PlayersScreen extends StatelessWidget {
  const PlayersScreen({super.key, required this.model, required this.onDone});
  final PlayerModel model;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final current = model.media?.serviceName;
      return ScreenFrame(
        title: 'Players',
        actions: [PillButton('Done', onDone, kind: PillKind.filled)],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.players.isEmpty) const ScreenNote('No players are open.'),
            for (final player in model.players)
              ScreenRow(
                icon: Icon(
                  player.playing ? Icons.graphic_eq : Icons.music_note,
                  size: 20,
                ),
                label: player.identity,
                detail: player.title.isEmpty ? null : player.title,
                selected: player.serviceName == current,
                trailing: player.serviceName == current
                    ? const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.check, size: 20),
                      )
                    : null,
                onTap: () {
                  model.pick(player.serviceName);
                  onDone();
                },
              ),
          ],
        ),
      );
    },
  );
}
