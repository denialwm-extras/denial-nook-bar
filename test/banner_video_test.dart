// SPDX-License-Identifier: GPL-3.0-only
// The separate video process, with the real ffmpeg and videos made here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:licorice_nook_bar/banner_media.dart';
import 'package:licorice_nook_bar/banner_video.dart';
import 'package:flutter_test/flutter_test.dart';

late Directory folder;

Future<String> make(String name, List<String> source, [int seconds = 1]) async {
  final path = '${folder.path}/$name';
  final result = await Process.run('/usr/bin/ffmpeg', [
    '-v', 'error', '-nostdin', '-y', '-f', 'lavfi', ...source, //
    '-t', '$seconds', '-pix_fmt', 'yuv420p', path,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return path;
}

bool alive(int pid) {
  try {
    // A killed process that was not collected yet has a Z here.
    final stat = File('/proc/$pid/stat').readAsStringSync();
    return stat.substring(stat.lastIndexOf(')') + 2)[0] != 'Z';
  } on FileSystemException {
    return false;
  }
}

Future<bool> gone(int pid) async {
  for (var i = 0; i < 100 && alive(pid); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return !alive(pid);
}

Matcher throwsProblem(BannerProblem problem) => throwsA(
  isA<BannerException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  const size = FrameSize(64, 36);
  late String clip;
  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('sidebar-video');
    // Red, then blue, with sound.
    clip = await make('clip.mp4', [
      '-i',
      "color=red:s=320x180:r=20:d=0.5,format=yuv420p[a];"
          "color=blue:s=320x180:r=20:d=0.5,format=yuv420p[b];"
          "[a][b]concat=n=2", //
      '-f', 'lavfi', '-i', 'sine', '-shortest',
    ]);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  FfmpegDecoder decoder({String? ffmpeg, String? ffprobe, Duration? patience}) {
    final d = FfmpegDecoder(
      ffmpeg: ffmpeg ?? '/usr/bin/ffmpeg',
      ffprobe: ffprobe ?? '/usr/bin/ffprobe',
      patience: patience ?? const Duration(seconds: 10),
    );
    addTearDown(d.close);
    return d;
  }

  Future<String> script(String name, String body) async {
    final file = File('${folder.path}/$name');
    await file.writeAsString('#!/bin/sh\n$body\n');
    await Process.run('/usr/bin/chmod', ['+x', file.path]);
    return file.path;
  }

  test('Reads the size, the length and the first frame', () async {
    final d = decoder();
    final info = await d.probe(clip);
    expect((info.width, info.height), (320, 180));
    expect(info.duration.inMilliseconds, closeTo(1000, 80));
    final frame = await d.frame(clip, size);
    expect(frame.length, size.bytes);
    expect(frame[0], greaterThan(200), reason: 'red');
    expect(frame[2], lessThan(60));
    expect(frame[3], 255);
    expect(d.pids, isEmpty, reason: 'both processes have ended');
  });

  test('Loops, and leaves nothing behind when closed', () async {
    final d = decoder();
    var turns = 0;
    var red = true;
    final twice = Completer<void>();
    d.play(
      clip,
      size,
      onFrame: (pixels) async {
        final now = pixels[0] > pixels[2];
        if (now && !red && ++turns == 2) twice.complete();
        red = now;
      },
      onFailed: () => twice.completeError('failed'),
    );
    await twice.future.timeout(const Duration(seconds: 15));
    final pid = d.pids.single;
    expect(alive(pid), true);
    d.close();
    expect(await gone(pid), true);
    final seen = d.received;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(d.received, seen);
  });

  test(
    'Gives at most 30 frames a second, and no more than there are',
    () async {
      final fast = await make('fast.mp4', ['-i', 'testsrc2=s=320x180:r=60'], 2);
      final slow = await make('slow.mp4', ['-i', 'testsrc2=s=320x180:r=5'], 2);
      Future<int> count(String path) async {
        final d = decoder();
        d.play(
          path,
          size,
          onFrame: (_) async {},
          onFailed: () => fail('failed'),
        );
        while (d.received == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final from = d.received;
        await Future<void>.delayed(const Duration(seconds: 2));
        d.close();
        return d.received - from;
      }

      final (a, b) = await (count(fast), count(slow)).wait;
      // ffmpeg gives the first half second at once.
      expect(a, inInclusiveRange(45, 80));
      expect(b, inInclusiveRange(7, 14));
    },
  );

  test('Asks for one video stream, no sound, and no shell', () async {
    final log = '${folder.path}/arguments';
    final fake = await script(
      'arguments.sh',
      'printf "%s\\n" "\$@" > "$log"; exec sleep 30',
    );
    final strange = '${folder.path}/a \$(touch x); "b" \'c\'.mp4';
    await File(clip).copy(strange);
    final d = decoder(ffmpeg: fake);
    d.play(strange, size, onFrame: (_) async {}, onFailed: () {});
    late List<String> arguments;
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (File(log).existsSync()) {
        arguments = File(log).readAsLinesSync();
        if (arguments.contains('pipe:1')) break;
      }
    }
    expect(arguments, contains(strange), reason: 'one argument, as it is');
    expect(arguments, containsAllInOrder(['-map', '0:v:0', '-an']));
    expect(arguments, containsAllInOrder(['-protocol_whitelist', 'file,pipe']));
    expect(
      arguments.where((a) => const {'alsa', 'pulse', 'jack'}.contains(a)),
      isEmpty,
    );
    final pid = d.pids.single;
    d.close();
    expect(await gone(pid), true);
  });

  test('Holds one frame while another is drawn, and drops the rest', () async {
    final d = decoder();
    var calls = 0;
    final hold = Completer<void>();
    late Uint8List held;
    late List<int> before;
    d.play(
      clip,
      size,
      onFrame: (pixels) {
        if (++calls > 1) return Future.value();
        held = pixels;
        before = pixels.toList();
        return hold.future;
      },
      onFailed: () => fail('failed'),
    );
    while (d.dropped < 12) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(calls, 1);
    expect(held, before, reason: 'never written while in use');
    hold.complete();
    while (calls < 3) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    d.close();
  });

  test('Closing while it starts leaves no process', () async {
    for (var i = 0; i < 10; i++) {
      final mark = '${folder.path}/start-$i.mp4';
      await File(clip).copy(mark);
      final d = decoder()
        ..play(mark, size, onFrame: (_) async {}, onFailed: () {});
      await Future<void>.delayed(Duration(milliseconds: i));
      d.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final left = await Process.run('/usr/bin/pgrep', ['-f', '--', mark]);
      expect(left.stdout, isEmpty, reason: 'closed after $i ms');
    }
  });

  test('ffmpeg ends by itself when the shell is killed', () async {
    // A parent of its own, as deniald would be, killed without a chance to
    // clean up.
    final parent = await Process.start('/usr/bin/python3', [
      '-c',
      'import subprocess,sys\n'
          'p=subprocess.Popen(sys.argv[1:],stdout=subprocess.PIPE)\n'
          'print(p.pid,flush=True)\n'
          'while p.stdout.read(4096): pass\n',
      '/usr/bin/ffmpeg', '-nostdin', '-v', 'quiet', '-re', //
      '-stream_loop', '-1', '-i', clip, '-map', '0:v:0', '-an', //
      '-pix_fmt', 'rgba', '-f', 'rawvideo', 'pipe:1',
    ]);
    final pid = int.parse(
      await parent.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first,
    );
    expect(alive(pid), true);
    parent.kill(ProcessSignal.sigkill);
    expect(await gone(pid), true);
  });

  group('Problems', () {
    test('No ffmpeg', () async {
      final d = decoder(ffmpeg: '/nonexistent', ffprobe: '/nonexistent');
      await expectLater(
        d.probe(clip),
        throwsProblem(BannerProblem.unavailable),
      );
      final failed = Completer<void>();
      d.play(clip, size, onFrame: (_) async {}, onFailed: failed.complete);
      await failed.future;
    });

    test('A file that is no video, is gone, or is no file', () async {
      final d = decoder();
      final text = File('${folder.path}/text.mp4')
        ..writeAsStringSync('not a video at all, only text');
      await expectLater(d.probe(text.path), throwsProblem(.broken));
      await expectLater(
        d.probe('${folder.path}/no.mp4'),
        throwsProblem(.missing),
      );
      await expectLater(d.probe(folder.path), throwsProblem(.missing));
      await expectLater(
        d.probe('https://example.invalid/a.mp4'),
        throwsProblem(.missing),
      );
    });

    test('A playlist cannot point anywhere, whatever its name', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      var asked = 0;
      server.listen((request) {
        asked++;
        request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/a.ts';
      final d = decoder();
      for (final (name, text) in [
        ('hls.mp4', '#EXTM3U\n#EXTINF:1,\n$url\n#EXT-X-ENDLIST\n'),
        ('hls-file.mp4', '#EXTM3U\n#EXTINF:1,\n$clip\n#EXT-X-ENDLIST\n'),
        ('list.mp4', "ffconcat version 1.0\nfile '$clip'\n"),
      ]) {
        final file = File('${folder.path}/$name')..writeAsStringSync(text);
        await expectLater(d.probe(file.path), throwsProblem(.broken));
        await expectLater(d.frame(file.path, size), throwsProblem(.broken));
      }
      expect(asked, 0);
    });

    test('A crash in the middle is told once', () async {
      final d = decoder();
      var failures = 0;
      final first = Completer<void>(), failed = Completer<void>();
      d.play(
        clip,
        size,
        onFrame: (_) async {
          if (!first.isCompleted) first.complete();
        },
        onFailed: () {
          failures++;
          failed.complete();
        },
      );
      await first.future;
      Process.killPid(d.pids.single, ProcessSignal.sigsegv);
      await failed.future;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(failures, 1);
      expect(d.pids, isEmpty);
    });

    test('Silence is ended', () async {
      final fake = await script('silent.sh', 'exec sleep 60');
      final d = decoder(
        ffmpeg: fake,
        ffprobe: fake,
        patience: const Duration(milliseconds: 300),
      );
      await expectLater(d.probe(clip), throwsProblem(.broken));
      final failed = Completer<void>();
      d.play(clip, size, onFrame: (_) async {}, onFailed: failed.complete);
      await failed.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(d.pids, isEmpty);
    });

    test('Much text about errors does not stop it', () async {
      final fake = await script(
        'loud.sh',
        'i=0; while [ \$i -lt 4000 ]; do i=\$((i+1)); '
            'echo "a long line about something that is wrong here" >&2; done; '
            'exec head -c ${size.bytes} /dev/zero',
      );
      final d = decoder(ffmpeg: fake);
      expect((await d.frame(clip, size)).length, size.bytes);
    });
  });

  test('A turned video and pixels that are not square', () async {
    final turned = '${folder.path}/turned.mp4';
    final result = await Process.run('/usr/bin/ffmpeg', [
      '-v', 'error', '-nostdin', '-display_rotation', '90', '-i', clip, //
      '-c', 'copy', turned,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final d = decoder();
    final info = await d.probe(turned);
    expect((info.width, info.height), (180, 320));
    final wide = await make('wide.mp4', [
      '-i',
      'color=red:s=360x288:r=10,setsar=16/15',
    ]);
    final other = await d.probe(wide);
    expect((other.width, other.height), (384, 288));
  });

  test('Never larger than the file, and bounded for a tall video', () {
    expect(FrameSize.cover(1920, 1080, 636, 126), const FrameSize(636, 358));
    expect(FrameSize.cover(320, 180, 636, 126), const FrameSize(320, 180));
    final tall = FrameSize.cover(1080, 19200, 848, 168);
    expect(tall.width * tall.height, lessThan(650 * 1000));
    expect(FrameSize.cover(1, 1, 636, 126), const FrameSize(1, 1));
  });

  test('What a file is comes from its content', () async {
    Future<BannerKind> kind(List<int> bytes) async {
      final file = File('${folder.path}/kind.jpg')..writeAsBytesSync(bytes);
      return bannerKind(file.path);
    }

    final rest = List.filled(16, 0);
    expect(await kind([...'GIF89a'.codeUnits, ...rest]), BannerKind.gif);
    expect(
      await kind([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8X'.codeUnits]),
      BannerKind.webp,
    );
    expect(await kind([0xff, 0xd8, 0xff, ...rest]), BannerKind.picture);
    expect(await bannerKind(clip), BannerKind.video);
    await expectLater(kind([1, 2]), throwsProblem(.broken));
    await expectLater(
      kind([0, 0, 0, 24, ...'ftypavif'.codeUnits, ...rest]),
      throwsProblem(.broken),
    );
  });
}
