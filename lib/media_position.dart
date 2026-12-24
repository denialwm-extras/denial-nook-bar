// SPDX-License-Identifier: GPL-3.0-only
/// Moving the playing track's position with one request per gesture.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:flutter/foundation.dart';

import 'player_choice.dart';

/// A seek to the exact end makes players skip or repeat the track.
const seekEndGuard = Duration(seconds: 1);

/// Spotify has closed itself when asked for the very start, so it is sent here
/// instead.
const spotifyStartGuard = Duration(seconds: 1);

/// How long a released position waits for the player before it lets go.
const seekSettle = Duration(seconds: 1);

/// How far a report may be from the requested position and still confirm it.
/// Players land on a key frame, and keep playing until they answer.
const seekTolerance = Duration(seconds: 2);

/// How long a player gets to settle on a new track before its position is
/// read again.
const rereadDelay = Duration(milliseconds: 400);

typedef TrackIdentity = ({
  String service,
  String id,
  String title,
  String artist,
  String album,
});

TrackIdentity trackIdentity(MprisPlaybackState p) => (
  service: p.serviceName,
  id: p.trackId,
  title: p.title,
  artist: p.artistLabel,
  album: p.album,
);

/// [fraction] of [length], kept [seekEndGuard] short of the end.
Duration seekTarget(Duration length, double fraction) {
  final last = length - seekEndGuard;
  if (last <= Duration.zero) return Duration.zero;
  final target = length * fraction.clamp(0.0, 1.0);
  return target > last ? last : target;
}

enum _Phase { idle, dragging, settling, cancelled }

/// Where the position bar is held while a gesture and its seek are pending.
///
/// Behaves like Denial's own mobile media card: moving only changes what is
/// shown, and [release] gives the one position to send.
class SeekHold extends ChangeNotifier {
  _Phase _phase = _Phase.idle;
  double? _held;
  Timer? _settle;
  TrackIdentity? _track;
  DateTime? _observedAt;
  Duration _target = Duration.zero;

  /// 0 to 1 while held, otherwise null: show the player's own position.
  double? get held => _held;

  void start(MprisPlaybackState playback, double fraction) {
    _settle?.cancel();
    _track = trackIdentity(playback);
    _phase = _Phase.dragging;
    _hold(fraction);
  }

  void move(double fraction) {
    // After a track change the rest of the gesture means nothing.
    if (_phase == _Phase.dragging) _hold(fraction);
  }

  /// Ends the gesture. The position to send, or null when it was cancelled.
  Duration? release(MprisPlaybackState playback) {
    if (_phase != _Phase.dragging ||
        !playback.seekable ||
        trackIdentity(playback) != _track) {
      cancel();
      _phase = _Phase.idle;
      return null;
    }
    _target = seekTarget(playback.length, _held!);
    if (isSpotify(playback) &&
        _target < spotifyStartGuard &&
        playback.length > spotifyStartGuard + seekEndGuard) {
      _target = spotifyStartGuard;
    }
    _observedAt = playback.observedAt;
    _phase = _Phase.settling;
    _settle = Timer(seekSettle, cancel);
    _hold(_target.inMicroseconds / playback.length.inMicroseconds);
    return _target;
  }

  /// Every report from the player, or null when there is none.
  void observe(MprisPlaybackState? playback) {
    if (_phase == _Phase.idle || _phase == _Phase.cancelled) return;
    if (playback == null ||
        !playback.seekable ||
        trackIdentity(playback) != _track) {
      cancel();
      return;
    }
    if (_phase == _Phase.settling &&
        playback.observedAt != _observedAt &&
        (playback.position - _target).abs() <= seekTolerance) {
      cancel();
    }
  }

  /// Shows the player's position again. A gesture in progress stays ignored.
  void cancel() {
    _settle?.cancel();
    _settle = null;
    _phase = _phase == _Phase.dragging || _phase == _Phase.cancelled
        ? _Phase.cancelled
        : _Phase.idle;
    if (_held == null) return;
    _held = null;
    notifyListeners();
  }

  void _hold(double fraction) {
    final value = fraction.clamp(0.0, 1.0);
    if (value == _held) return;
    _held = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }
}
