// SPDX-License-Identifier: GPL-3.0-only
/// Which player the shell follows when there is more than one.
library;

import 'package:denial_flutter_sdk/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _prefix = 'org.mpris.MediaPlayer2.';

/// The Spotify application itself, not a browser that plays Spotify.
bool isSpotify(MprisPlaybackState player) =>
    player.serviceName == '${_prefix}spotify' ||
    player.serviceName.startsWith('${_prefix}spotify.') ||
    const {
      'spotify',
      'com.spotify.client',
    }.contains(player.desktopEntry.toLowerCase());

/// Always prefers Spotify, paused or not, until the user picks another player.
/// Kept for the session, so closing the sidebar does not forget a pick.
class PlayerChoice {
  String? _manual;
  String? _preferred;

  /// The player this plugin asked the shell to follow, if any.
  String? get chosen => _manual ?? _preferred;

  void pick(String serviceName) {
    _manual = serviceName;
    _preferred = null;
  }

  /// Forgets a choice whose player is gone, as the host does. It asks for
  /// nothing, so it also runs while the sidebar is closed: a player that comes
  /// back later is a new one.
  void observe(List<MprisPlaybackState> players) {
    bool gone(String? service) =>
        players.every((p) => p.serviceName != service);
    if (gone(_manual)) _manual = null;
    if (gone(_preferred)) _preferred = null;
  }

  /// The player to choose now, or null to change nothing. Each appearance of
  /// Spotify is answered once, so a choice made elsewhere in Denial holds. A
  /// pick holds for as long as its player runs.
  String? prefer(List<MprisPlaybackState> players) {
    observe(players);
    if (chosen != null) return null;
    return _preferred = players.where(isSpotify).firstOrNull?.serviceName;
  }
}

final playerChoiceProvider = Provider<PlayerChoice>((_) => PlayerChoice());
