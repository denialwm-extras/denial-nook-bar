// SPDX-License-Identifier: GPL-3.0-only
/// tool/install.sh in a temporary folder. Every program that could change the
/// system is a stand-in that only writes down how it was called.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const commit = 'dfbb300b6f97a89752c9b9233d4975b6eec959ec';

late Directory home;
String path(String name) => '${home.path}/$name';
String get package => path('my plugins/licorice_nook_bar');

void script(String name, String body) {
  final file = File(path(name))..createSync(recursive: true);
  file.writeAsStringSync('#!/bin/sh\n$body\n');
  Process.runSync('/bin/chmod', ['+x', file.path]);
}

/// Writes its name and what it was given.
void fake(String name, [String body = '']) => script(
  'bin/$name',
  '{ printf "$name"; for a; do printf " [%s]" "\$a"; done; echo; } '
      '>> "${path('calls')}"\n$body',
);

List<String> get calls {
  final file = File(path('calls'));
  return file.existsSync() ? file.readAsLinesSync() : [];
}

typedef Run = ({int code, String out, String err});

Future<Run> install({
  String answer = 'y\n',
  List<String> arguments = const [],
  Map<String, String> environment = const {},
}) async {
  final process = await Process.start(
    '$package/tool/install.sh',
    arguments,
    workingDirectory: home.path,
    includeParentEnvironment: false,
    environment: {
      'PATH': path('bin'),
      'HOME': home.path,
      'TMPDIR': path('tmp'),
      'PREFIX': path('usr'),
      ...environment,
    },
  );
  process.stdin.done.ignore();
  process.stdin.write(answer);
  process.stdin.close().ignore();
  final (out, err, code) = await (
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(utf8.decoder).join(),
    process.exitCode,
  ).wait;
  // Nothing is left behind, however it ends.
  expect(Directory(path('tmp')).listSync(), isEmpty);
  return (code: code, out: out, err: err);
}

void main() {
  setUp(() {
    home = Directory.systemTemp.createTempSync('sidebar-install');
    for (final name in ['bin', 'tmp', 'programs', 'usr/bin']) {
      Directory(path(name)).createSync(recursive: true);
    }
    // Only what cannot do any harm is the real one.
    for (final name in ['dirname', 'grep', 'mktemp', 'rm', 'env', 'mkdir']) {
      Link(path('bin/$name')).createSync('/usr/bin/$name');
    }
    Directory('$package/tool').createSync(recursive: true);
    File('pubspec.yaml').copySync('$package/pubspec.yaml');
    final original = File('tool/install.sh').readAsStringSync();
    final here = original.replaceFirst(
      '\nprograms=/usr/bin\n',
      '\nprograms="${path('programs')}"\n',
    );
    expect(here, isNot(original));
    File('tool/install.sh').copySync('$package/tool/install.sh');
    File('$package/tool/install.sh').writeAsStringSync(here);

    script('bin/id', 'echo 1000');
    fake('denial-plugins');
    fake('git', '''
case "\$*" in
  "init -q "*) mkdir -p "\$3/services/screen/screen-record" ;;
  *rev-parse*) echo $commit ;;
esac''');
    fake('cargo', r'''
echo "target [$CARGO_TARGET_DIR] [${CARGO_BUILD_TARGET-unset}]" >> "$HOME/calls"
mkdir -p target/release
echo built > target/release/screen-record''');
    fake('make', r'''
[ -f target/release/screen-record ] || exit 1
echo '#!/bin/sh' > "$HOME/bin/screen-record"''');
    fake('sudo', r'"$@"');
    for (final name in ['grim', 'slurp', 'gpu-screen-recorder', 'ffmpeg']) {
      script('programs/$name', '');
    }
  });
  tearDown(() {
    Process.runSync('/bin/chmod', ['-R', 'u+w', home.path]);
    home.deleteSync(recursive: true);
  });

  final adds = 'denial-plugins [add] ';
  List<String> plugins() => [
    for (final call in calls)
      if (call.startsWith('denial-plugins')) call,
  ];
  void present() {
    script('bin/screen-record', '');
    Process.runSync('/bin/chmod', ['+x', path('bin/screen-record')]);
  }

  test('Says everything first, and does nothing without a yes', () async {
    for (final answer in ['', '\n', 'n\n', 'no\n', 'yellow\n']) {
      final run = await install(answer: answer);
      expect(run.code, 1);
      expect(run.out, contains('Nothing was changed.'));
      for (final said in [
        commit,
        '${path('usr')}/bin/screen-record',
        package,
        'denial-plugins add',
        'denial-plugins apply',
      ]) {
        expect(run.out.split('Continue?').first, contains(said));
      }
      expect(calls, isEmpty, reason: answer);
    }
  });

  test('Builds the pinned screen-record, then adds and applies', () async {
    final run = await install(
      environment: {
        'CARGO_TARGET_DIR': '/elsewhere',
        'CARGO_BUILD_TARGET': 'other',
        'DESTDIR': '/elsewhere',
        'TARGET': 'other',
      },
    );
    expect(run.code, 0, reason: run.err);
    final work = RegExp(r'^git \[init\] \[-q\] \[(.*)\]$')
        .firstMatch(calls.first)![1]!;
    expect(work, startsWith(path('tmp')));
    expect(calls, [
      'git [init] [-q] [$work]',
      'git [-C] [$work] [fetch] [-q] [--depth] [1] '
          '[https://github.com/denialwm/phonewave.git] [$commit]',
      'git [-C] [$work] [checkout] [-q] [--detach] [FETCH_HEAD]',
      'git [-C] [$work] [rev-parse] [HEAD]',
      'cargo [build] [--release] [--locked]',
      'target [target] [unset]',
      'make [install] [PREFIX=${path('usr')}] [DESTDIR=] [TARGET=]',
      '$adds[$package]',
      'denial-plugins [apply]',
    ]);
    expect(run.out, contains('denial-plugins undo'));
  });

  test('Goes to /usr unless told otherwise', () async {
    final run = await install(answer: 'n\n', environment: {'PREFIX': ''});
    expect(run.out, contains('install /usr/bin/screen-record'));
  });

  test('Uses sudo only to install, and only where it is needed', () async {
    Process.runSync('/bin/chmod', ['a-w', path('usr/bin')]);
    final run = await install();
    expect(run.code, 0, reason: run.err);
    expect(run.out, contains('screen-record, using sudo'));
    expect(calls.where((c) => c.startsWith('sudo')), [
      'sudo [make] [install] [PREFIX=${path('usr')}] [DESTDIR=] [TARGET=]',
    ]);
  });

  test('Keeps a screen-record that is there', () async {
    present();
    for (final name in ['git', 'cargo', 'make', 'sudo']) {
      File(path('bin/$name')).deleteSync();
    }
    final run = await install();
    expect(run.code, 0, reason: run.err);
    expect(run.out, contains('keep screen-record'));
    expect(calls, ['$adds[$package]', 'denial-plugins [apply]']);
  });

  test('Warns about each missing program and goes on', () async {
    present();
    expect((await install()).out, isNot(contains('Not found')));
    for (final name in ['grim', 'slurp', 'gpu-screen-recorder', 'ffmpeg']) {
      File(path('programs/$name')).deleteSync();
      final run = await install();
      expect(run.code, 0);
      expect(run.out, contains('  - $name: '));
      script('programs/$name', '');
    }
  });

  group('Stops before asking when', () {
    Future<void> stops(String why, {Map<String, String>? environment}) async {
      final run = await install(environment: environment ?? const {});
      expect(run.code, 1);
      expect(run.err, contains(why));
      expect(run.out, isNot(contains('Continue?')));
      expect(calls, isEmpty);
    }

    test('it runs as root', () {
      script('bin/id', 'echo 0');
      return stops('as your own user');
    });
    test('a program that it needs is missing', () async {
      for (final name in ['git', 'cargo', 'make', 'denial-plugins']) {
        final file = File(path('bin/$name'));
        final aside = file.renameSync(path('aside'));
        await stops(name);
        aside.renameSync(file.path);
      }
    });
    test('sudo is needed and missing', () {
      Process.runSync('/bin/chmod', ['a-w', path('usr/bin')]);
      File(path('bin/sudo')).deleteSync();
      return stops('sudo is needed');
    });
    test('PREFIX is not a full path', () {
      return stops('full path', environment: {'PREFIX': 'usr'});
    });
    test('it is not in the plugin', () {
      File('$package/pubspec.yaml').writeAsStringSync('name: other\n');
      return stops('Nook Bar for Denial folder');
    });
  });

  group('Does not touch the plugins when', () {
    Future<void> leaves(String why) async {
      final run = await install();
      expect(run.code, isNot(0));
      expect(run.err, contains(why));
      expect(plugins(), isEmpty);
    }

    test('the download fails', () {
      fake('git', r'case "$*" in *fetch*) exit 1 ;; esac');
      return leaves('could not be downloaded');
    });
    test('it got another version', () async {
      fake('git', r'case "$*" in *rev-parse*) echo 0123 ;; esac');
      await leaves('not the expected version');
      expect(calls.where((c) => c.startsWith('cargo')), isEmpty);
    });
    test('the build fails, or leaves nothing', () async {
      fake('cargo', 'exit 1');
      await leaves('could not be built');
      fake('cargo');
      await leaves('left no screen-record');
      expect(calls.where((c) => c.startsWith('make')), isEmpty);
    });
    test('screen-record cannot be installed', () {
      fake('make', 'exit 1');
      return leaves('could not be installed');
    });
    test('it is interrupted', () async {
      fake('cargo', r'kill -TERM $PPID');
      final run = await install();
      expect(run.code, 143);
      expect(plugins(), isEmpty);
    });
  });

  test('Does not apply what could not be added', () async {
    present();
    fake('denial-plugins', 'exit 1');
    final run = await install();
    expect(run.code, 1);
    expect(plugins(), ['$adds[$package]']);
  });

  test('Says how to undo a selection that was not applied', () async {
    present();
    fake('denial-plugins', r'[ "$1" != apply ]');
    final run = await install();
    expect(run.code, 1);
    expect(run.err, contains('denial-plugins remove licorice_nook_bar'));
    expect(run.out, isNot(contains('Done.')));
  });

  test('Help and unknown words change nothing', () async {
    expect((await install(arguments: ['--help'])).out, contains('Usage'));
    expect((await install(arguments: ['--yes'])).code, 2);
    expect(calls, isEmpty);
  });
}
