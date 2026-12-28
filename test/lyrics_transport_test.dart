// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:licorice_nook_bar/lyrics.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeTransport implements LyricsTransport {
  FakeTransport(this.reply);
  final Future<LyricsResponse> Function(Uri) reply;
  bool closed = false;
  Uri? uri;
  @override
  Future<LyricsResponse> get(Uri uri) {
    this.uri = uri;
    return reply(uri);
  }

  @override
  void close() {
    closed = true;
  }
}

/// One word with a time per given text, so that no search follows.
String wordFile(String text) =>
    "version: '1.0'\nlines:\n- text: $text\n  start_ms: 1000\n  "
    'end_ms: 3000\n  words:\n  - text: $text\n    start_ms: 1000\n';

LyricsResponse json(int code, Object? body, {String? retry}) => LyricsResponse(
  code,
  Stream.value(utf8.encode(jsonEncode(body))),
  retryAfter: retry,
);

LyricsResponse reply(
  int code, {
  String? retry,
  String text = 'Synthetic text',
  bool instrumental = false,
  bool words = true,
}) => json(code, {
  'plainLyrics': text,
  'syncedLyrics': '[00:01.00]$text',
  'hasWordSync': words,
  'lyricsfile': words ? wordFile(text) : null,
  'instrumental': instrumental,
}, retry: retry);

/// An entry of a search, with word times unless told otherwise.
Map<String, Object?> entry(
  String text, {
  String title = 'Synthetic',
  String artist = 'Test artist',
  num seconds = 100,
  bool words = true,
  String? file,
}) => {
  'trackName': title,
  'artistName': artist,
  'duration': seconds,
  'instrumental': false,
  'plainLyrics': text,
  'syncedLyrics': '[00:01.00]$text',
  'hasWordSync': words,
  'lyricsfile': file ?? (words ? wordFile(text) : null),
};
Future<Lyrics?> fetch(
  LyricsClient client, {
  String title = 'Synthetic',
  String artist = 'Test artist',
  String album = 'Fixture',
  int seconds = 100,
  bool consent = true,
}) => client.fetch(
  consent: consent,
  title: title,
  artist: artist,
  album: album,
  seconds: seconds,
);
void main() {
  test(
    '200 parses synthetic lyrics, all metadata encoded, response closed',
    () async {
      final transport = FakeTransport((_) async => reply(200));
      final client = LyricsClient(transport: () => transport);
      final result = await fetch(
        client,
        title: 'A & B',
        artist: 'Test / Artist',
      );
      expect(result!.plain, 'Synthetic text');
      expect(result.lines.single.time, const Duration(seconds: 1));
      expect(transport.uri!.queryParameters, {
        'track_name': 'A & B',
        'artist_name': 'Test / Artist',
        'album_name': 'Fixture',
        'duration': '100',
      });
      expect(transport.closed, true);
    },
  );
  test('no consent or incomplete metadata creates no transport', () async {
    final client = LyricsClient(
      transport: () => throw StateError('Network forbidden'),
    );
    expect(await fetch(client, consent: false), null);
    expect(await fetch(client, seconds: 0), null);
    expect(await fetch(client, artist: ''), null);
  });
  test('A request says which program sends it, and where it is from', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final agents = <String?>[];
    server.listen((request) {
      agents.add(request.headers.value('user-agent'));
      request.response.close();
    });
    final transport = HttpLyricsTransport();
    addTearDown(transport.close);
    await transport.get(Uri.http('127.0.0.1:${server.port}'));
    expect(agents, [
      'LicoriceNookBar/0.0.0 (https://github.com/licorice-plugins/licorice_nook_bar)',
    ]);
  });
  test('404 has no lyrics and closes transport', () async {
    final t = FakeTransport((_) async => reply(404));
    expect(await fetch(LyricsClient(transport: () => t)), null);
    expect(t.closed, true);
  });
  test('instrumental response retained', () async {
    expect(
      (await fetch(
        LyricsClient(
          transport: () =>
              FakeTransport((_) async => reply(200, instrumental: true)),
        ),
      ))!.instrumental,
      true,
    );
  });
  final now = DateTime.utc(2030, 1, 1);
  for (final (name, header, delay) in [
    ('seconds', '12', const Duration(seconds: 12)),
    (
      'HTTP date',
      HttpDate.format(now.add(const Duration(seconds: 30))),
      const Duration(seconds: 30),
    ),
    ('malformed', 'not-a-date', const Duration(seconds: 60)),
    ('missing', null, const Duration(seconds: 60)),
    ('negative', '-1', const Duration(seconds: 60)),
    (
      'past',
      HttpDate.format(now.subtract(const Duration(seconds: 1))),
      Duration.zero,
    ),
  ]) {
    test('Retry-After $name', () async {
      var clock = now;
      var calls = 0;
      final client = LyricsClient(
        now: () => clock,
        transport: () {
          calls++;
          return FakeTransport(
            (_) async => calls == 1 ? reply(429, retry: header) : reply(200),
          );
        },
      );
      await expectLater(fetch(client), throwsA(isA<HttpException>()));
      if (delay > Duration.zero) {
        await expectLater(fetch(client), throwsA(isA<HttpException>()));
        expect(calls, 1);
        clock = clock.add(delay);
      }
      expect((await fetch(client))!.plain, 'Synthetic text');
      expect(calls, 2);
    });
  }
  test('offline is surfaced and transport closes', () async {
    final t = FakeTransport(
      (_) async => throw const SocketException('Synthetic offline'),
    );
    await expectLater(
      fetch(LyricsClient(transport: () => t)),
      throwsA(isA<SocketException>()),
    );
    expect(t.closed, true);
  });
  test('timeout aborts transport and ignores its late result', () async {
    final delayed = Completer<LyricsResponse>();
    var calls = 0;
    final first = FakeTransport((_) => delayed.future);
    final client = LyricsClient(
      timeout: const Duration(milliseconds: 5),
      transport: () {
        calls++;
        return calls == 1
            ? first
            : FakeTransport((_) async => reply(200, text: 'Replacement'));
      },
    );
    await expectLater(fetch(client), throwsA(isA<TimeoutException>()));
    expect(first.closed, true);
    delayed.complete(reply(200, text: 'Late'));
    await Future<void>.delayed(Duration.zero);
    expect((await fetch(client))!.plain, 'Replacement');
    expect(calls, 2);
  });
  test('size bound is enforced before retaining oversized chunk', () async {
    final t = FakeTransport(
      (_) async =>
          LyricsResponse(200, Stream.value(List.filled(512 * 1024 + 1, 65))),
    );
    await expectLater(
      fetch(LyricsClient(transport: () => t)),
      throwsA(isA<FormatException>()),
    );
    expect(t.closed, true);
  });
  test('malformed JSON and non-200 fail visibly', () async {
    await expectLater(
      fetch(
        LyricsClient(
          transport: () => FakeTransport(
            (_) async =>
                LyricsResponse(200, Stream.value(utf8.encode('invalid'))),
          ),
        ),
      ),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      fetch(
        LyricsClient(transport: () => FakeTransport((_) async => reply(503))),
      ),
      throwsA(isA<HttpException>()),
    );
  });
  test('rapid track change cancels immediately; stale 429 cannot throttle new track', () async {
    final delayed = Completer<LyricsResponse>();
    final first = FakeTransport((_) => delayed.future);
    var calls = 0;
    final client = LyricsClient(
      transport: () {
        calls++;
        return calls == 1
            ? first
            : FakeTransport((_) async => reply(200, text: 'Current'));
      },
    );
    final old = fetch(client, title: 'Old');
    final current = fetch(client, title: 'Current');
    expect(await old, null);
    expect(first.closed, true);
    expect((await current)!.plain, 'Current');
    delayed.complete(reply(429, retry: '999'));
    await Future<void>.delayed(Duration.zero);
    expect((await fetch(client, title: 'Third'))!.plain, 'Current');
    expect(calls, 3);
  });
  test('consent revocation and dispose cancel stalled requests', () async {
    final transports = <FakeTransport>[];
    final gates = <Completer<LyricsResponse>>[];
    final client = LyricsClient(
      transport: () {
        final gate = Completer<LyricsResponse>();
        gates.add(gate);
        final t = FakeTransport((_) => gate.future);
        transports.add(t);
        return t;
      },
    );
    final pending = fetch(client);
    expect(await fetch(client, consent: false), null);
    expect(await pending, null);
    expect(transports.first.closed, true);
    final pending2 = fetch(client);
    client.cancel();
    expect(await pending2, null);
    expect(transports.last.closed, true);
    for (final gate in gates) {
      gate.complete(reply(200));
    }
  });
  test(
    'bounded 20-track cache, all query metadata are cache identity',
    () async {
      var calls = 0;
      final client = LyricsClient(
        transport: () {
          calls++;
          return FakeTransport((_) async => reply(200));
        },
      );
      await fetch(client);
      await fetch(client);
      expect(calls, 1);
      await fetch(client, artist: 'Other');
      await fetch(client, seconds: 101);
      await fetch(client, album: 'Other');
      expect(calls, 4);
      for (var i = 0; i < 20; i++) {
        await fetch(client, title: 'Track $i');
      }
      await fetch(client);
      expect(calls, 25);
    },
  );
  group('Word times from a search', () {
    late List<Uri> asked;
    late Object? found;
    late LyricsClient client;
    late int searchCode;
    setUp(() {
      asked = [];
      searchCode = 200;
      client = LyricsClient(
        transport: () => FakeTransport((uri) async {
          asked.add(uri);
          return uri.path == '/api/search'
              ? json(searchCode, found, retry: '30')
              : reply(200, text: 'First', words: false);
        }),
      );
    });
    test('One search with title and artist only, then the cache', () async {
      found = [entry('Better')];
      final lyrics = await fetch(client);
      expect(lyrics!.lines.single.text, 'Better');
      expect(lyrics.hasWords, true);
      expect(asked.map((u) => u.path), ['/api/get', '/api/search']);
      expect(asked.last.queryParameters, {
        'track_name': 'Synthetic',
        'artist_name': 'Test artist',
      });
      expect((await fetch(client))!.lines.single.text, 'Better');
      expect(asked.length, 2);
    });
    test('The exact song with word times is not searched for', () async {
      client = LyricsClient(
        transport: () => FakeTransport((uri) async {
          asked.add(uri);
          return reply(200);
        }),
      );
      await fetch(client);
      expect(asked.length, 1);
    });
    test(
      'Capitals and punctuation do not matter, two seconds are allowed',
      () async {
        found = [
          entry(
            'Better',
            title: 'SYN-thetic!',
            artist: 'test artist.',
            seconds: 101.9,
          ),
        ];
        expect((await fetch(client))!.lines.single.text, 'Better');
      },
    );
    for (final (name, wrong) in <(String, Object?)>[
      ('another length', [entry('Wrong', seconds: 102.5)]),
      ('no length', [entry('Wrong')..remove('duration')]),
      ('another title', [entry('Wrong', title: 'Synthetic, live')]),
      ('another artist', [entry('Wrong', artist: 'Someone')]),
      ('no word times', [entry('Wrong', words: false)]),
      ('a broken file', [entry('Wrong', file: 'lines: [')]),
      ('nothing', <Object?>[]),
      ('no list', {'message': 'Synthetic'}),
      ('odd entries', [1, null, 'x', <Object?>[]]),
    ]) {
      test('With $name the first answer stands', () async {
        found = wrong;
        expect((await fetch(client))!.lines.single.text, 'First');
        await fetch(client);
        expect(asked.length, 2);
      });
    }
    test('A wrong entry does not hide a right one after it', () async {
      found = [entry('Wrong', seconds: 200), entry('Better')];
      expect((await fetch(client))!.lines.single.text, 'Better');
    });
    test('A busy service keeps the first answer and stops requests', () async {
      searchCode = 429;
      found = null;
      expect((await fetch(client))!.lines.single.text, 'First');
      expect((await fetch(client))!.lines.single.text, 'First');
      await expectLater(
        fetch(client, title: 'Another'),
        throwsA(isA<HttpException>()),
      );
      expect(asked.length, 2);
    });
    test(
      'A failed search keeps the first answer and is not repeated',
      () async {
        searchCode = 500;
        found = null;
        expect((await fetch(client))!.lines.single.text, 'First');
        expect((await fetch(client))!.lines.single.text, 'First');
        expect(asked.length, 2);
      },
    );
    test('A search that never answers, or is cut short, runs once', () async {
      final transports = <FakeTransport>[];
      client = LyricsClient(
        searchTimeout: const Duration(milliseconds: 5),
        transport: () {
          final t = FakeTransport(
            (uri) => uri.path == '/api/search'
                ? Completer<LyricsResponse>().future
                : Future.value(reply(200, text: 'First', words: false)),
          );
          transports.add(t);
          return t;
        },
      );
      expect((await fetch(client))!.lines.single.text, 'First');
      expect(transports.every((t) => t.closed), true);
      final cut = fetch(client, title: 'Cut');
      while (transports.length < 4) {
        await Future<void>.delayed(Duration.zero);
      }
      client.cancel();
      expect(await cut, null);
      expect(transports.last.closed, true);
      expect((await fetch(client, title: 'Cut'))!.lines.single.text, 'First');
      expect(transports.length, 4);
    });
    test(
      'A song that is not there is neither searched nor asked for again',
      () async {
        client = LyricsClient(
          transport: () => FakeTransport((uri) async {
            asked.add(uri);
            return reply(404);
          }),
        );
        expect(await fetch(client), null);
        expect(await fetch(client), null);
        expect(asked.length, 1);
      },
    );
  });
}
