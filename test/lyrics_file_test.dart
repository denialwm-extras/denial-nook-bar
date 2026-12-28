// SPDX-License-Identifier: GPL-3.0-only
// Every song here is invented.
import 'package:licorice_nook_bar/lyrics.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(int value) => Duration(milliseconds: value);

const song = '''
version: '1.0'
metadata:
  title: Paper boats
  duration_ms: 60000
  instrumental: false
lines:
- text: 'Paper boats don''t sleep'
  start_ms: 1000
  end_ms: 3000
  words:
  - text: 'Paper '
    start_ms: 1000
  - text: 'boats '
    start_ms: 1400
  - text: 'don''t '
    start_ms: 1900
  - text: sleep
    start_ms: 2300
- text: (over the harbour)
  start_ms: 4000
  end_ms: 6000
  words:
  - text: '(over '
    start_ms: 4000
  - text: 'the '
    start_ms: 4500
  - text: har
    start_ms: 4800
  - text: bour)
    start_ms: 5200
plain: |-
  Paper boats don't sleep
''';

String words(LyricLine line) => line.words
    .map(
      (w) =>
          '${w.joined ? '+' : ''}${w.text}@${w.start.inMilliseconds}'
          '-${w.end.inMilliseconds}',
    )
    .join(' ');

void main() {
  test('Words end where the next starts, the last where the line ends', () {
    final lines = parseLyricsFile(song)!;
    expect(lines.map((l) => l.text), [
      "Paper boats don't sleep",
      '(over the harbour)',
    ]);
    expect(
      words(lines.first),
      "Paper@1000-1400 boats@1400-1900 don't@1900-2300 sleep@2300-3000",
    );
    expect(lines.first.end, ms(3000));
  });
  test('Syllables are one word from the first one on', () {
    expect(
      words(parseLyricsFile(song)!.last),
      '(over@4000-4500 the@4500-4800 harbour)@4800-6000',
    );
  });
  test('Indented lists and double quotes read the same', () {
    final indented = song
        .split('\n')
        .map((row) => row.startsWith(RegExp('[- ]')) ? '  $row' : row)
        .join('\n')
        .replaceAll("'Paper '", '"Paper "');
    expect(
      words(parseLyricsFile(indented)!.first),
      words(parseLyricsFile(song)!.first),
    );
  });
  test('A text that goes on in the next row is one line', () {
    final lines = parseLyricsFile('''
lines:
- text: One long row that
    goes on
  start_ms: 10
- text: 'A quoted row that

    goes on too'
  start_ms: 20
''')!;
    expect(lines.first.text, 'One long row that goes on');
    expect(
      lines.last.text.replaceAll(RegExp(' +'), ' '),
      'A quoted row that goes on too',
    );
  });
  test('Scripts without spaces keep one word per time', () {
    final line = parseLyricsFile('''
lines:
- text: 紙の舟
  start_ms: 0
  end_ms: 900
  words:
  - text: 紙
    start_ms: 0
  - text: の
    start_ms: 300
  - text: 舟
    start_ms: 600
''')!.single;
    expect(words(line), '紙@0-300 +の@300-600 +舟@600-900');
  });
  test('Lines out of order are sorted, and never overlap', () {
    final lines = parseLyricsFile('''
lines:
- text: Second
  end_ms: 9000
  start_ms: 5000
- text: First
  start_ms: 1000
  end_ms: 7000
''')!;
    expect(lines.map((l) => l.text), ['First', 'Second']);
    expect(lines.first.end, ms(5000));
  });
  test('Without the end of a line, its last word holds to the next line', () {
    final lines = parseLyricsFile('''
lines:
- text: One two
  start_ms: 1000
  words:
  - text: 'One '
    start_ms: 1000
  - text: two
    start_ms: 1500
- text: Last
  start_ms: 3000
  words:
  - text: Last
    start_ms: 3000
''')!;
    expect(lines.first.end, null);
    expect(words(lines.first), 'One@1000-1500 two@1500-3000');
    expect(words(lines.last), 'Last@3000-3000', reason: 'No invented end');
  });
  test('A word without a time, or times backwards: the line glows whole', () {
    for (final second in ['', '    start_ms: 200\n', '    start_ms: soon\n']) {
      final line = parseLyricsFile(
        'lines:\n- text: One two\n  start_ms: 1000\n  words:\n'
        "  - text: 'One '\n    start_ms: 1000\n  - text: two\n$second",
      )!.single;
      expect(line.words, isEmpty);
      expect(line.text, 'One two');
    }
  });
  test('A line without any time falls back to syncedLyrics', () {
    final lyrics = Lyrics({
      'lyricsfile': song.replaceFirst('  start_ms: 4000\n', ''),
      'syncedLyrics': '[00:01.00]Older',
    });
    expect(
      lyrics.lines.first.text,
      "Paper boats don't sleep",
      reason: 'Its first word has a time',
    );
    expect(
      Lyrics({
        'lyricsfile': 'lines:\n- text: No time\n- text: B\n  start_ms: 5\n',
        'syncedLyrics': '[00:01.00]Older',
      }).lines.single.text,
      'Older',
    );
  });
  test('Broken, huge and empty files never throw', () {
    final many = List.filled(2001, '- text: a\n  start_ms: 1\n').join();
    for (final file in [
      '',
      'lines:',
      'lines: []',
      'lines: [',
      'lines:\n- ',
      'lines:\n  text: x',
      "lines:\n- text: 'never closed\n  start_ms: 1\n${'  x\n' * 5000}",
      'lines:\n- text: "bad \\x escape"\n  start_ms: 1',
      'lines:\n$many',
      'lines:\n- text: a\n  start_ms: -5',
      'lines:\n- text: a\n  start_ms: 999999999999999999999999',
      '\u0000\u0001: \n-\n--\n  - - -',
    ]) {
      final lyrics = Lyrics({
        'lyricsfile': file,
        'syncedLyrics': '[00:01.00]Older',
      });
      expect(lyrics.lines.single.text, 'Older');
    }
    // Cut anywhere, it reads or it does not. It never throws.
    for (var i = 0; i < song.length; i++) {
      parseLyricsFile(song.substring(0, i));
    }
  });
  test('Fields of the wrong kind are as good as missing', () {
    final lyrics = Lyrics({
      'lyricsfile': 5,
      'syncedLyrics': <int>[],
      'plainLyrics': true,
    });
    expect(lyrics.lines, isEmpty);
    expect(lyrics.plain, '');
  });
  test('A time without text ends the line before it', () {
    final lines = parseLrc(
      '[00:01.00]One\n[00:03.00]\n[00:09.00]Two\n[99999999999:1]No',
    );
    expect(lines.map((l) => l.text), ['One', 'Two']);
    expect(lines.first.end, ms(3000));
    expect(lines.last.end, null);
  });
}
