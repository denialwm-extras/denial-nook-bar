// SPDX-License-Identifier: GPL-3.0-only
/// Lyrics from LRCLIB: what they hold, how they are read and how they are
/// asked for.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// A file from the service may be anything. More than this is no song.
const _maximumLines = 2000;
const _maximumWords = 200;
const _maximumText = 1000;
const _maximumReply = 512 * 1024;

/// A search answers with twenty whole songs.
const _maximumSearch = 1024 * 1024;

/// How far a song's length may be from the playing one and still be the same
/// recording.
const _sameRecording = 2;

/// A word and when it is sung. [end] is the next word's start, or for the last
/// word the line's end. It equals [start] when the source gives neither.
class LyricWord {
  const LyricWord(this.text, this.start, this.end, {this.joined = false});
  final String text;
  final Duration start;
  final Duration end;

  /// Written against the word before it, as in Chinese or Japanese.
  final bool joined;
}

class LyricLine {
  const LyricLine(this.time, this.text, {this.end, this.words = const []});
  final Duration time;
  final String text;

  /// When singing stops, only if the source says so.
  final Duration? end;

  /// Empty unless the source has a time for every word.
  final List<LyricWord> words;
}

/// Lines with a time, in order. A time without text ends the line before it.
List<LyricLine> parseLrc(String value) {
  final marks = <(Duration, String)>[];
  final stamp = RegExp(r'\[(\d{1,3}):(\d{1,2}(?:\.\d{1,6})?)\]');
  for (final line in const LineSplitter().convert(value)) {
    final matches = stamp.allMatches(line).toList();
    if (matches.isEmpty) continue;
    final text = _short(line.substring(matches.last.end).trim());
    for (final match in matches) {
      if (marks.length >= _maximumLines) break;
      final seconds = int.parse(match[1]!) * 60 + double.parse(match[2]!);
      marks.add((Duration(milliseconds: (seconds * 1000).round()), text));
    }
  }
  _sortByTime(marks, (mark) => mark.$1);
  return [
    for (final (i, (time, text)) in marks.indexed)
      if (text.isNotEmpty)
        LyricLine(
          time,
          text,
          end: i + 1 < marks.length && marks[i + 1].$2.isEmpty
              ? marks[i + 1].$1
              : null,
        ),
  ];
}

String _short(String text) =>
    text.length <= _maximumText ? text : text.substring(0, _maximumText);

/// Keeps the source's order for equal times, which List.sort does not promise.
void _sortByTime<T>(List<T> list, Duration Function(T) time) {
  final order = {for (final (i, item) in list.indexed) item: i};
  list.sort((a, b) {
    final byTime = time(a).compareTo(time(b));
    return byTime != 0 ? byTime : order[a]!.compareTo(order[b]!);
  });
}

/// Reads the lines of LRCLIB's `lyricsfile`. It is YAML, of which the service
/// writes one small shape, and only that shape is read here. Null means that
/// the file has no usable line times: use `syncedLyrics` instead.
List<LyricLine>? parseLyricsFile(String value) {
  final raw = _readLines(value);
  if (raw == null) return null;
  raw.removeWhere(
    (line) =>
        line.text.trim().isEmpty &&
        line.words.every((word) => word.text.trim().isEmpty),
  );
  if (raw.isEmpty) return null;
  final timed = <(Duration, _RawLine)>[];
  for (final line in raw) {
    final starts = [?line.start, ...line.words.map((w) => w.start).nonNulls];
    // Half a song is worse than the plain line times.
    if (starts.isEmpty) return null;
    timed.add((Duration(milliseconds: starts.reduce(min)), line));
  }
  _sortByTime(timed, (line) => line.$1);
  return [
    for (final (i, (start, line)) in timed.indexed)
      _line(start, line, i + 1 < timed.length ? timed[i + 1].$1 : null),
  ];
}

LyricLine _line(Duration start, _RawLine line, Duration? next) {
  Duration? end = line.end == null ? null : Duration(milliseconds: line.end!);
  if (end != null && end <= start) end = null;
  if (end != null && next != null && end > next) end = next;
  final text = line.text.trim().isEmpty
      ? line.words.map((w) => w.text).join().trim()
      : line.text.trim();
  return LyricLine(
    start,
    _short(text),
    end: end,
    words: _words(line, text, end ?? next),
  );
}

/// Every word with its time, or none: a line where one is missing glows whole.
List<LyricWord> _words(_RawLine line, String text, Duration? lineEnd) {
  final raw = line.words.where((w) => w.text.trim().isNotEmpty).toList();
  if (raw.isEmpty || raw.any((w) => w.start == null)) return const [];
  final joined = _joined(raw, text);
  final parts = <({String text, Duration start, bool joined})>[];
  for (final (i, word) in raw.indexed) {
    final part = word.text.trim();
    final start = Duration(milliseconds: word.start!);
    if (joined[i] && parts.isNotEmpty && !_standsAlone(part)) {
      final before = parts.last;
      if (!_standsAlone(before.text)) {
        // Syllables. The word starts with its first one.
        parts.last = (
          text: before.text + part,
          start: before.start < start ? before.start : start,
          joined: before.joined,
        );
        continue;
      }
    }
    parts.add((text: part, start: start, joined: joined[i]));
  }
  for (var i = 1; i < parts.length; i++) {
    // Times that run backwards belong to no order this could guess.
    if (parts[i].start < parts[i - 1].start) return const [];
  }
  return [
    for (final (i, part) in parts.indexed)
      LyricWord(
        part.text,
        part.start,
        _latest(
          part.start,
          i + 1 < parts.length ? parts[i + 1].start : lineEnd,
        ),
        joined: part.joined,
      ),
  ];
}

Duration _latest(Duration a, Duration? b) => b == null || b < a ? a : b;

/// Whether each word is written against the one before it. The line's own text
/// says so. When the two differ, the words' own spaces do.
List<bool> _joined(List<_RawWord> words, String text) {
  final result = <bool>[];
  var at = 0;
  for (final word in words) {
    final part = word.text.trim();
    final found = text.indexOf(part, at);
    if (found < 0 || text.substring(at, found).trim().isNotEmpty) {
      return [
        for (final (i, word) in words.indexed)
          i > 0 &&
              !words[i - 1].text.endsWith(' ') &&
              !word.text.startsWith(' '),
      ];
    }
    result.add(result.isNotEmpty && found == at);
    at = found + part.length;
  }
  return result;
}

/// Scripts that put no space between words.
bool _standsAlone(String text) => text.runes.any(
  (c) =>
      c >= 0x2E80 && c <= 0x9FFF ||
      c >= 0xF900 && c <= 0xFAFF ||
      c >= 0xFF00 && c <= 0xFFEF ||
      c >= 0x0E00 && c <= 0x0EFF ||
      c >= 0x1000 && c <= 0x109F ||
      c >= 0x1780 && c <= 0x17FF ||
      c >= 0x20000 && c <= 0x3FFFF,
);

class _RawWord {
  String text = '';
  int? start;
}

class _RawLine {
  String text = '';
  int? start;
  int? end;
  final words = <_RawWord>[];
}

final _entry = RegExp(r'^(text|start_ms|end_ms|words)\s*:(?:\s+(.*))?$');

List<_RawLine>? _readLines(String value) {
  final rows = const LineSplitter().convert(value);
  var i = rows.indexWhere((row) => RegExp(r'^lines\s*:\s*$').hasMatch(row));
  if (i < 0) return null;
  final lines = <_RawLine>[];
  _RawWord? word;
  int? lineColumn;
  int? wordColumn;
  for (i++; i < rows.length; i++) {
    var row = rows[i];
    if (row.trim().isEmpty) continue;
    var column = row.length - row.trimLeft().length;
    row = row.substring(column);
    final item = row == '-' || row.startsWith('- ');
    if (column == 0 && !item) break;
    if (item) {
      lineColumn ??= column;
      if (column <= lineColumn) {
        if (lines.length >= _maximumLines) return null;
        lines.add(_RawLine());
        word = null;
        wordColumn = null;
      } else {
        wordColumn ??= column;
        if (column != wordColumn) return null;
        if (lines.last.words.length >= _maximumWords) return null;
        lines.last.words.add(word = _RawWord());
      }
      final rest = row.substring(1);
      column += 1 + rest.length - rest.trimLeft().length;
      row = rest.trimLeft();
      if (row.isEmpty) continue;
    }
    if (lines.isEmpty) return null;
    if (word != null && column <= wordColumn!) {
      word = null;
      wordColumn = null;
    }
    final entry = _entry.firstMatch(row);
    if (entry == null) continue;
    var scalar = entry[2]?.trimRight() ?? '';
    if (entry[1] == 'text') {
      // A long text goes on in the rows below, indented deeper than its key.
      final quote = scalar.startsWith("'") || scalar.startsWith('"')
          ? scalar[0]
          : null;
      final block = RegExp(r'^[|>][-+\d]*$').hasMatch(scalar);
      if (block) scalar = '';
      while (i + 1 < rows.length && scalar.length <= _maximumText) {
        final next = rows[i + 1];
        final deeper = next.length - next.trimLeft().length > column;
        if (quote != null
            ? _closed(scalar, quote)
            : next.trim().isEmpty || !deeper) {
          break;
        }
        scalar = '$scalar ${next.trim()}';
        i++;
      }
      final text = quote == null ? scalar.trim() : _unquote(scalar, quote);
      if (text == null) return null;
      word == null ? lines.last.text = text : word.text = text;
    } else {
      final number = double.tryParse(scalar);
      if (number == null || !number.isFinite || number < 0 || number > 1e8) {
        continue;
      }
      if (entry[1] == 'start_ms') {
        word == null
            ? lines.last.start = number.round()
            : word.start = number.round();
      } else if (entry[1] == 'end_ms' && word == null) {
        lines.last.end = number.round();
      }
    }
  }
  return lines;
}

/// Whether [scalar], which opens with [quote], also closes with it.
bool _closed(String scalar, String quote) {
  if (scalar.length < 2) return false;
  if (quote == "'") {
    var i = 1;
    while (i < scalar.length) {
      if (scalar[i] != "'") {
        i++;
      } else if (i + 1 < scalar.length && scalar[i + 1] == "'") {
        i += 2;
      } else {
        return true;
      }
    }
    return false;
  }
  for (var i = 1; i < scalar.length; i++) {
    if (scalar[i] == r'\') {
      i++;
    } else if (scalar[i] == '"') {
      return true;
    }
  }
  return false;
}

String? _unquote(String scalar, String quote) {
  if (!_closed(scalar, quote)) return null;
  if (quote == "'") {
    return scalar.substring(1, scalar.lastIndexOf("'")).replaceAll("''", "'");
  }
  try {
    return jsonDecode(scalar.substring(0, scalar.lastIndexOf('"') + 1))
        as String;
  } on FormatException {
    // An escape that JSON does not have.
    return null;
  }
}

class Lyrics {
  Lyrics(Map<String, dynamic> json)
    : instrumental = json['instrumental'] == true,
      plain = _text(json['plainLyrics']),
      lines = _best(json);
  final bool instrumental;
  final String plain;
  final List<LyricLine> lines;

  bool get hasWords => lines.any((line) => line.words.isNotEmpty);

  /// The file, if it has word times. Without them both say the same, and the
  /// older field is the better tried one.
  static List<LyricLine> _best(Map<String, dynamic> json) {
    final file = parseLyricsFile(_text(json['lyricsfile']));
    if (file != null && file.any((line) => line.words.isNotEmpty)) return file;
    final synced = parseLrc(_text(json['syncedLyrics']));
    return synced.isEmpty && file != null ? file : synced;
  }
}

String _text(Object? value) => value is String ? value : '';

/// A streamed reply, so size limits apply before retaining an entire body.
class LyricsResponse {
  const LyricsResponse(this.statusCode, this.body, {this.retryAfter});
  final int statusCode;
  final Stream<List<int>> body;
  final String? retryAfter;
}

/// A request-scoped transport. Closing it aborts its network activity.
abstract interface class LyricsTransport {
  Future<LyricsResponse> get(Uri uri);
  void close();
}

class HttpLyricsTransport implements LyricsTransport {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  @override
  Future<LyricsResponse> get(Uri uri) async {
    final request = await _client.getUrl(uri);
    request.headers.set(
      'User-Agent',
      'LicoriceNookBar/0.0.0 (https://github.com/licorice-plugins/licorice_nook_bar)',
    );
    final response = await request.close();
    return LyricsResponse(
      response.statusCode,
      response,
      retryAfter: response.headers.value('retry-after'),
    );
  }

  @override
  void close() => _client.close(force: true);
}

/// Retry-After allows either seconds or an RFC HTTP-date, not an ISO date.
DateTime lyricsRetryDeadline(String? header, DateTime now) {
  final delta = int.tryParse(header?.trim() ?? '');
  if (delta != null && delta >= 0) return now.add(Duration(seconds: delta));
  if (header != null) {
    try {
      final date = HttpDate.parse(header);
      return date.isBefore(now) ? now : date;
    } on HttpException {
      // A malformed header: use a careful delay.
    }
  }
  return now.add(const Duration(seconds: 60));
}

/// Titles and artists are the same when their letters and digits are.
String _plainName(Object? value) =>
    _text(value)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

class LyricsClient {
  LyricsClient({
    LyricsTransport Function()? transport,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 10),
    this.searchTimeout = const Duration(seconds: 4),
  }) : _transport = transport ?? HttpLyricsTransport.new,
       _now = now ?? DateTime.now;
  final LyricsTransport Function() _transport;
  final DateTime Function() _now;
  final Duration timeout;

  /// Shorter, because lyrics are already at hand while it runs.
  final Duration searchTimeout;

  /// What the service answered. A null is a song it does not have.
  final _cache = <String, Lyrics?>{};
  LyricsTransport? _active;
  Completer<Lyrics?>? _cancellation;
  int _generation = 0;
  DateTime? _retryAt;

  void cancel() {
    _generation++;
    final cancellation = _cancellation;
    _cancellation = null;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete(null);
    }
    _active?.close();
    _active = null;
  }

  /// The lyrics of a song, or null when there are none or [cancel] came first.
  ///
  /// When the exact song has no word times, one search looks for another entry
  /// of the same recording that has them. Whatever goes wrong there, the first
  /// answer stands, and the song is not searched for again.
  Future<Lyrics?> fetch({
    required bool consent,
    required String title,
    required String artist,
    required String album,
    required int seconds,
  }) async {
    cancel();
    if (!consent || title.isEmpty || artist.isEmpty || seconds <= 0) {
      return null;
    }
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': title,
      'artist_name': artist,
      'album_name': album,
      'duration': '$seconds',
    });
    final key = uri.toString();
    if (_cache.containsKey(key)) return _cache[key];
    if (_busy) throw const HttpException(_busyMessage);
    final generation = _generation;
    final cancellation = _cancellation = Completer<Lyrics?>();
    Future<Lyrics?> find() async {
      final json = await _json(uri, generation, _maximumReply, timeout);
      if (generation != _generation) return null;
      final first = json == null ? null : Lyrics(json as Map<String, dynamic>);
      // Kept before the search, so that a search cut short is not repeated.
      _keep(key, first);
      if (first == null || first.instrumental || first.hasWords) return first;
      try {
        final found = await _json(
          Uri.https('lrclib.net', '/api/search', {
            'track_name': title,
            'artist_name': artist,
          }),
          generation,
          _maximumSearch,
          searchTimeout,
        );
        if (generation != _generation) return null;
        final better = _withWords(found, title, artist, seconds);
        if (better != null) _keep(key, better);
        return better ?? first;
      } catch (_) {
        return first;
      }
    }

    try {
      return await Future.any([find(), cancellation.future]);
    } catch (_) {
      if (generation != _generation) return null;
      rethrow;
    } finally {
      if (generation == _generation) _generation++;
      if (identical(_cancellation, cancellation)) _cancellation = null;
    }
  }

  static const _busyMessage = 'Lyrics service is busy. Try again later.';

  bool get _busy => _retryAt != null && _now().isBefore(_retryAt!);

  void _keep(String key, Lyrics? lyrics) {
    if (!_cache.containsKey(key) && _cache.length >= 20) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = lyrics;
  }

  static Lyrics? _withWords(
    Object? found,
    String title,
    String artist,
    int seconds,
  ) {
    if (found is! List) return null;
    for (final entry in found.whereType<Map<String, dynamic>>()) {
      final length = entry['duration'];
      if (entry['hasWordSync'] != true ||
          length is! num ||
          (length - seconds).abs() > _sameRecording ||
          _plainName(entry['trackName'] ?? entry['name']) !=
              _plainName(title) ||
          _plainName(entry['artistName']) != _plainName(artist)) {
        continue;
      }
      final lyrics = Lyrics(entry);
      if (lyrics.hasWords) return lyrics;
    }
    return null;
  }

  /// One request with a transport of its own. Null is "not found", and also
  /// the answer to a request that is no longer wanted.
  Future<Object?> _json(
    Uri uri,
    int generation,
    int limit,
    Duration timeout,
  ) async {
    final transport = _active = _transport();
    Future<Object?> read() async {
      final response = await transport.get(uri);
      if (generation != _generation || response.statusCode == 404) return null;
      if (response.statusCode == 429) {
        _retryAt = lyricsRetryDeadline(response.retryAfter, _now());
        throw const HttpException(_busyMessage);
      }
      if (response.statusCode != 200) {
        throw const HttpException('Lyrics service unavailable');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.body) {
        if (generation != _generation) return null;
        if (bytes.length + chunk.length > limit) {
          throw const FormatException('Lyrics response too large');
        }
        bytes.add(chunk);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes()));
    }

    try {
      return await read().timeout(timeout);
    } finally {
      transport.close();
      if (identical(_active, transport)) _active = null;
    }
  }
}
