// SPDX-License-Identifier: GPL-3.0-only
/// Where every word of a song is and how it looks at any instant.
///
/// Nothing here keeps state between two instants. A pause, a seek or a lost
/// frame can therefore never leave a word half grown or a verse in the wrong
/// place: the next frame asks again with the position it has.
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics.dart';

/// Milliseconds since the start of the song.
typedef Instant = double;

/// Room at the left, so that the glow and the growth of the first word stay on
/// the card.
const lyricsInset = 4.0;

const _verseGap = 8.0;
const _verseChange = 300.0, _verseLead = 150.0;
const _rowChange = 200.0, _rowLead = 120.0;
const _lightUp = 120.0;

/// A silence this long gets its own three dots.
const lyricsPause = Duration(seconds: 4);

/// Text size and row height. The first is the size of every verse. The others
/// are only for a verse without word times that has more rows than fit: with no
/// time for its rows, it cannot move up while it is sung.
const _sizes = [
  (22.0, 26.0),
  (18.0, 22.0),
  (16.0, 20.0),
  (14.0, 17.0),
  (13.0, 15.0),
  (12.0, 14.0),
];

Instant _at(Duration time) => time.inMicroseconds / 1000;

double _progress(Instant now, Instant from, double length) =>
    length <= 0 ? (now >= from ? 1 : 0) : ((now - from) / length).clamp(0, 1);

/// The slowest a letter is taken to be sung, so that the words of a verse
/// followed by a long silence do not crawl across it.
const _perLetter = 120;

/// Word times for a verse that has only its own: the time until [until] is
/// shared among the words by their length. An estimate, and empty when there is
/// no time to share. Only the screen uses it; [LyricLine.words] stays as the
/// source wrote it.
List<LyricWord> estimateWords(LyricLine line, Duration? until) {
  final texts = line.text
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  final letters = texts.fold(0, (sum, word) => sum + word.length + 1);
  var span = Duration(milliseconds: letters * _perLetter);
  if (until != null && until - line.time < span) span = until - line.time;
  if (texts.isEmpty || span <= Duration.zero) return const [];
  var before = 0;
  Duration after(int count) => line.time + span * (count / letters);
  return [
    for (final word in texts)
      LyricWord(word, after(before), after(before += word.length + 1)),
  ];
}

/// How lit and how grown a sung word is, both from 0 to 1.
({double lit, double growth}) wordAt(Instant now, Instant start, Instant end) {
  final wave = _Wave(start, end);
  return (lit: _progress(now, start, _lightUp), growth: wave.at(now));
}

/// The swell of one word: it rises, holds and settles.
class _Wave {
  _Wave(this.start, Instant end) : duration = max(0, end - start) {
    top = start + rise;
    settle = max(top, min(end, start + 3000));
    this.end = settle + (long ? 400 : 240);
  }
  final Instant start;
  final double duration;
  late final Instant top, settle, end;
  bool get long => duration >= 1000;
  double get rise => long ? 500 : (duration * 0.35).clamp(90, 260);

  /// A very short word that swells in full would flash.
  double get weight => ui.lerpDouble(0.7, 1, _progress(duration, 150, 250))!;

  double at(Instant now) {
    if (now <= start || now >= end) return 0;
    if (now < top) {
      return weight *
          Curves.easeOutCubic.transform(_progress(now, start, rise));
    }
    return weight *
        (1 -
            Curves.easeInOutCubic.transform(
              _progress(now, settle, end - settle),
            ));
  }
}

/// A text at its place in a row.
class SceneText {
  SceneText(this.text, this.x, this.width);
  final String text;
  final double x, width;
}

/// What is painted as one: a word with its time, a row of a verse without word
/// times, or a dot of a pause.
class ScenePiece {
  ScenePiece({
    required this.texts,
    required this.x,
    required this.width,
    required this.row,
    this.start,
    this.end,
  });
  final List<SceneText> texts;
  final double x, width;
  final int row;

  /// Null when the source has no time for it.
  final Instant? start, end;

  bool get dot => texts.isEmpty;
  bool get long => end != null && end! - start! >= 1000;
  String get text => texts.map((t) => t.text).join(' ');
}

class SceneItem {
  SceneItem({
    required this.start,
    required this.line,
    required this.pieces,
    required this.top,
    required this.fontSize,
    required this.rowHeight,
    required this.rows,
    required this.byWord,
    required this.rightToLeft,
  });
  final Instant start;

  /// Null for a pause.
  final LyricLine? line;
  final List<ScenePiece> pieces;

  /// In the list, whose first item is at 0.
  final double top;
  final double fontSize, rowHeight;
  final int rows;
  final bool byWord, rightToLeft;
  double get height => rows * rowHeight;
}

/// The list goes to [target] from [begin] on.
typedef _Stop = ({Instant begin, double length, double target});

class LyricsScene {
  LyricsScene({
    required this.lines,
    required this.area,
    required this.wrap,
    required this.style,
    this.textScale = 1,
    this.reduced = false,
  }) {
    _build();
  }
  final List<LyricLine> lines;

  /// The height it is seen through, once any change of height is over.
  final double area;

  /// The width at which rows break.
  final double wrap;

  /// The family of the letters. Size and height are set here.
  final TextStyle style;
  final double textScale;

  /// Only colors change, and at once.
  final bool reduced;

  final items = <SceneItem>[];
  final _stops = <_Stop>[];
  final _moves = <(Instant, Instant)>[];
  final _widths = <(double, String), double>{};

  bool get small => area < 60;

  /// Where the current verse begins, from the top of the area.
  late final double anchor = small ? 2 : _rowHeight + _verseGap;
  late final double _rowHeight = _sizes.first.$2 * textScale;

  int _rowsThatFit(double rowHeight) =>
      max(1, ((area - anchor + 0.01) / rowHeight).floor());

  TextStyle styleOf(SceneItem item) => _style(item.fontSize, item.rowHeight);
  TextStyle _style(double size, double rowHeight) => style.copyWith(
    fontSize: size,
    height: rowHeight / size,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );

  double _measure(String text, double size, double rowHeight) =>
      _widths[(size, text)] ??= _width(text, _style(size, rowHeight));

  static double _width(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  void _build() {
    var top = 0.0;
    void add(SceneItem item) {
      items.add(item);
      top += item.height + _verseGap;
    }

    if (lines.isNotEmpty && lines.first.time >= lyricsPause) {
      add(_pause(0, _at(lines.first.time), top));
    }
    for (final (i, line) in lines.indexed) {
      final next = i + 1 < lines.length ? lines[i + 1].time : null;
      add(_verse(line, line.end ?? next, top));
      final end = line.end;
      if (end != null &&
          i + 1 < lines.length &&
          lines[i + 1].time - end >= lyricsPause) {
        add(_pause(_at(end), _at(lines[i + 1].time), top));
      }
    }
    _time();
  }

  SceneItem _pause(Instant from, Instant to, double top) {
    final third = (to - from) / 3;
    return SceneItem(
      start: from,
      line: null,
      top: top,
      fontSize: _sizes.first.$1 * textScale,
      rowHeight: _rowHeight,
      rows: 1,
      byWord: true,
      rightToLeft: false,
      pieces: [
        for (var i = 0; i < 3; i++)
          ScenePiece(
            texts: const [],
            x: lyricsInset + 20.0 * i,
            width: 10,
            row: 0,
            start: from + third * i,
            end: from + third * (i + 1),
          ),
      ],
    );
  }

  SceneItem _verse(LyricLine line, Duration? until, double top) {
    final timed = line.words.isNotEmpty
        ? line.words
        : estimateWords(line, until);
    final byWord = timed.isNotEmpty;
    final words = byWord
        ? timed
        : [
            for (final word in line.text.split(RegExp(r'\s+')))
              if (word.isNotEmpty) LyricWord(word, line.time, line.time),
          ];
    final rightToLeft = _rightToLeft.hasMatch(line.text);
    late List<List<(LyricWord, SceneText)>> rows;
    late double size, rowHeight;
    for (final (points, height) in _sizes) {
      size = points * textScale;
      rowHeight = height * textScale;
      rows = _rows(words, size, rowHeight);
      if (byWord || rows.length <= _rowsThatFit(rowHeight)) break;
    }
    double x(SceneText text) =>
        lyricsInset + (rightToLeft ? wrap - text.x - text.width : text.x);
    return SceneItem(
      start: _at(line.time),
      line: line,
      top: top,
      fontSize: size,
      rowHeight: rowHeight,
      rows: rows.length,
      byWord: byWord,
      rightToLeft: rightToLeft,
      pieces: [
        for (final (r, row) in rows.indexed)
          if (byWord)
            for (final (word, text) in row)
              ScenePiece(
                texts: [SceneText(text.text, 0, text.width)],
                x: x(text),
                width: text.width,
                row: r,
                start: _at(word.start),
                end: _at(word.end),
              )
          else if (row.isNotEmpty)
            _whole(r, [
              for (final (_, text) in row)
                SceneText(text.text, x(text), text.width),
            ]),
      ],
    );
  }

  static final _rightToLeft = RegExp(
    r'^[^A-Za-z\u00C0-\u02AF\u0370-\u058F]*[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]',
  );

  ScenePiece _whole(int row, List<SceneText> texts) {
    final left = texts.map((t) => t.x).reduce(min);
    final right = texts.map((t) => t.x + t.width).reduce(max);
    return ScenePiece(
      texts: [for (final t in texts) SceneText(t.text, t.x - left, t.width)],
      x: left,
      width: right - left,
      row: row,
    );
  }

  /// Breaks a verse once, with every word at rest.
  List<List<(LyricWord, SceneText)>> _rows(
    List<LyricWord> words,
    double size,
    double rowHeight,
  ) {
    double width(String text) => _measure(text, size, rowHeight);
    final gap = width('a a') - 2 * width('a') + 3;
    final rows = <List<(LyricWord, SceneText)>>[[]];
    var x = 0.0;
    void put(LyricWord word, String text, bool joined) {
      final w = width(text);
      var at = rows.last.isEmpty || joined ? x : x + gap;
      if (rows.last.isNotEmpty && at + w > wrap) {
        rows.add([]);
        at = 0;
      }
      rows.last.add((word, SceneText(text, at, w)));
      x = at + w;
    }

    for (final word in words) {
      if (width(word.text) <= wrap) {
        put(word, word.text, word.joined);
        continue;
      }
      // Longer than a row, as a sentence in Chinese or Japanese is.
      var part = '';
      var first = true;
      void flush() {
        if (part.isEmpty) return;
        put(word, part, !first || word.joined);
        first = false;
        part = '';
      }

      for (final character in word.text.characters) {
        if (part.isNotEmpty && width(part + character) > wrap) flush();
        part += character;
      }
      flush();
    }
    return rows;
  }

  void _time() {
    _stops.add((begin: double.negativeInfinity, length: 0, target: 0));
    for (final (i, item) in items.indexed) {
      if (i > 0) {
        _stop(
          item.start - (reduced || item.line == null ? 0 : _verseLead),
          _verseChange,
          item.top,
        );
      } else {
        _move(item.start - (reduced ? 0 : _verseLead), _verseChange);
      }
      if (!item.byWord) continue;
      final until = i + 1 < items.length
          ? items[i + 1].start - _verseLead
          : double.infinity;
      final fit = _rowsThatFit(item.rowHeight);
      var row = 0;
      for (final piece in item.pieces) {
        final start = piece.start!;
        if (piece.row > row) {
          row = piece.row;
          final begin = start - (reduced ? 0 : _rowLead);
          if (row >= fit && begin < until) {
            _stop(
              begin,
              _rowChange,
              item.top + (row - fit + 1) * item.rowHeight,
            );
          }
        }
        if (piece.dot) {
          _move(start, piece.end! - start + 240);
        } else {
          final wave = _Wave(start, piece.end!);
          _move(start, max(wave.rise, _lightUp));
          if (!reduced) _move(wave.settle, wave.end - wave.settle);
        }
      }
    }
    _moves.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(Instant, Instant)>[];
    for (final move in _moves) {
      if (merged.isNotEmpty && move.$1 <= merged.last.$2) {
        merged.last = (merged.last.$1, max(merged.last.$2, move.$2));
      } else {
        merged.add(move);
      }
    }
    _moves
      ..clear()
      ..addAll(merged);
  }

  void _stop(Instant begin, double length, double target) {
    _move(begin, length);
    _stops.add((
      begin: max(begin, _stops.last.begin),
      length: reduced ? 0 : length,
      target: target,
    ));
  }

  void _move(Instant begin, double length) =>
      _moves.add((begin, reduced ? begin : begin + length));

  static double _glide(Instant now, Instant begin, double length) =>
      Motion.md3EmphasizedDecelerate.transform(_progress(now, begin, length));

  /// How far the list has moved up.
  double offsetAt(Instant now) {
    var last = _last(_stops.length, (i) => _stops[i].begin <= now);
    var done = last;
    while (done > 0 && now < _stops[done].begin + _stops[done].length) {
      done--;
    }
    var offset = _stops[done].target;
    for (var i = done + 1; i <= last; i++) {
      final stop = _stops[i];
      offset +=
          (stop.target - _stops[i - 1].target) *
          _glide(now, stop.begin, stop.length);
    }
    return offset;
  }

  /// The last index for which [holds], which is true up to some point, or 0.
  static int _last(int length, bool Function(int) holds) {
    var low = 0, high = length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      holds(middle) ? low = middle : high = middle - 1;
    }
    return low;
  }

  double _entered(int i, Instant now) {
    if (i >= items.length) return 0;
    final item = items[i];
    if (reduced) return now >= item.start ? 1 : 0;
    return _glide(
      now,
      item.start - (item.line == null ? 0 : _verseLead),
      _verseChange,
    );
  }

  /// From 0 to 1, how much [i] is the current item. Two items cross over while
  /// one follows the other.
  double activity(int i, Instant now) =>
      (_entered(i, now) - _entered(i + 1, now)).clamp(0, 1);

  /// The last item that has started, or -1 before the first.
  int currentAt(Instant now) {
    if (items.isEmpty || now < items.first.start) return -1;
    return _last(items.length, (i) => items[i].start <= now);
  }

  /// The items with something between [from] and [to] of the list.
  Iterable<int> between(double from, double to) sync* {
    if (items.isEmpty) return;
    for (
      var i = _last(items.length, (i) => items[i].top <= from);
      i < items.length && items[i].top < to;
      i++
    ) {
      yield i;
    }
  }

  /// How lit and how grown a piece is by its own time alone. Without a time it
  /// is lit, and grows with its verse.
  ({double lit, double growth}) pieceAt(ScenePiece piece, Instant now) {
    final start = piece.start;
    if (start == null) return (lit: 1, growth: reduced ? 0 : 1);
    if (reduced) return (lit: now >= start ? 1 : 0, growth: 0);
    if (!piece.dot) return wordAt(now, start, piece.end!);
    final end = piece.end!;
    return (
      lit: _progress(now, start, end - start),
      growth:
          Curves.easeOutCubic.transform(_progress(now, start, 260)) *
          (1 - Curves.easeInOutCubic.transform(_progress(now, end, 240))),
    );
  }

  /// [now] while something moves, otherwise when it next does. Null when
  /// nothing will.
  Instant? nextMove(Instant now) {
    if (_moves.isEmpty) return null;
    final i = _last(_moves.length, (i) => _moves[i].$1 <= now);
    final (begin, end) = _moves[i];
    if (begin > now) return begin;
    if (now < end) return now;
    return i + 1 < _moves.length ? _moves[i + 1].$1 : null;
  }
}
