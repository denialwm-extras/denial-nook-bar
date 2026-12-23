// SPDX-License-Identifier: GPL-3.0-only
/// How the cards of the first page share its height.
library;

import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';

const cardGap = 8.0, bannerSmall = 48.0, bannerFull = 84.0;

/// The heights that do not depend on the room there is.
@immutable
class PageParts {
  const PageParts({
    required this.profile,
    required this.sliders,
    required this.buttons,
    required this.listMinimum,
    required this.summary,
    required this.player,
    required this.footer,
    required this.footerOpen,
    this.lyrics = 0,
    this.lyricsSmall = 0,
  });

  /// The header without its banner.
  final double profile;
  final double sliders, buttons;

  /// The notifications with room for one whole group, and without a list.
  /// Neither depends on how many there are, so the page never jumps when one
  /// arrives.
  final double listMinimum, summary;
  final double player, footer;
  final bool footerOpen;

  /// The room the lyrics want, and what is left to them when there is less.
  /// 0 for a player without lyrics.
  final double lyrics, lyricsSmall;

  /// The player's card with [area] for its lyrics.
  double playerWith(double area) => area <= 0 ? player : player + area + 6;
}

@immutable
class PageLayout {
  const PageLayout({
    required this.list,
    required this.banner,
    required this.notifications,
    required this.footer,
    required this.top,
    required this.player,
    required this.lyrics,
  });

  /// The lyrics give way before the notifications lose their list, and go
  /// altogether before the page has to scroll.
  factory PageLayout.of(double height, PageParts p) {
    double rest(double area) =>
        height -
        5 * cardGap -
        p.profile -
        p.sliders -
        p.buttons -
        p.playerWith(area) -
        p.footer;
    bool lists(double area) =>
        !p.footerOpen && rest(area) >= bannerSmall + p.listMinimum;
    final small = min(p.lyrics, p.lyricsSmall);
    final area = lists(p.lyrics)
        ? p.lyrics
        : lists(small) || rest(small) >= bannerSmall + p.summary
        ? small
        : 0.0;
    final list = lists(area);
    final left = rest(area);
    final player = p.playerWith(area);
    final banner = list
        ? left >= bannerFull + p.listMinimum
              ? bannerFull
              : bannerSmall
        : (left - p.summary).clamp(bannerSmall, bannerFull);
    final top = banner + p.profile + p.sliders + p.buttons + 2 * cardGap;
    final notifications = list ? left - banner : p.summary;
    final room = height - 3 * cardGap - notifications - player - p.footer;
    return PageLayout(
      list: list,
      banner: banner,
      notifications: notifications,
      footer: p.footer,
      top: room < top ? room : top,
      player: player,
      lyrics: area,
    );
  }

  final bool list;
  final double banner, notifications, footer;

  /// The player's card, and the lyrics in it once they have their height.
  final double player, lyrics;

  /// The room for the header, the sliders and the buttons. Less than they need
  /// when they scroll.
  final double top;

  /// Every height moves at the same pace, so that their sum stays the same.
  static PageLayout lerp(PageLayout a, PageLayout b, double t) {
    double mix(double x, double y) => lerpDouble(x, y, t)!;
    return PageLayout(
      list: t < 1 ? a.list || b.list : b.list,
      banner: mix(a.banner, b.banner),
      notifications: mix(a.notifications, b.notifications),
      footer: mix(a.footer, b.footer),
      top: mix(a.top, b.top),
      player: mix(a.player, b.player),
      // Shrinking lyrics stay as they are behind the edge that closes.
      lyrics: t < 1 && b.lyrics == 0 ? a.lyrics : b.lyrics,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PageLayout &&
      other.list == list &&
      other.banner == banner &&
      other.notifications == notifications &&
      other.footer == footer &&
      other.top == top &&
      other.player == player &&
      other.lyrics == lyrics;
  @override
  int get hashCode =>
      Object.hash(list, banner, notifications, footer, top, player, lyrics);
}
