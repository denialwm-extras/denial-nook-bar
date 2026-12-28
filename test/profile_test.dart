// SPDX-License-Identifier: GPL-3.0-only
// Denial's profile, read from temporary folders only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:licorice_nook_bar/denial_profile.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(base.loadReviewFonts);
  late Directory root;
  late Directory profile;
  setUp(() {
    root = Directory.systemTemp.createTempSync('sidebar_profile_');
    profile = Directory('${root.path}/denial/plugins/denial_desktop/profile');
  });
  tearDown(() => root.deleteSync(recursive: true));

  void save(Object? name, {Object? schema = 1, Object? called}) {
    profile.createSync(recursive: true);
    // As Denial saves it: a new file moved over the old one.
    File('${profile.path}/next')
      ..writeAsStringSync(
        jsonEncode({'schema': schema, 'displayName': called, 'avatar': name}),
      )
      ..renameSync('${profile.path}/profile.json');
  }

  File photo(String name, [List<int>? bytes]) {
    profile.createSync(recursive: true);
    return File('${profile.path}/$name')..writeAsBytesSync(bytes ?? png);
  }

  Future<String> read() async =>
      (await DenialProfileReader(profile).read()).photo;
  Future<String> name() async =>
      (await DenialProfileReader(profile).read()).name;

  test('Follows XDG_CONFIG_HOME, then ~/.config, then nothing', () {
    String? path(Map<String, String> e) => denialProfileDirectory(e)?.path;
    const tail = 'denial/plugins/denial_desktop/profile';
    expect(path({'XDG_CONFIG_HOME': '/x', 'HOME': '/h'}), '/x/$tail');
    expect(path({'HOME': '/h'}), '/h/.config/$tail');
    expect(path({'XDG_CONFIG_HOME': 'rel', 'HOME': '/h'}), '/h/.config/$tail');
    expect(path({}), null);
  });

  test('Reads a valid photo and refuses everything else', () async {
    const name = 'avatar-1700000000-42.png';
    expect(await read(), '', reason: 'no folder');
    expect(root.listSync(), isEmpty, reason: 'and none is created');
    save(name);
    expect(await read(), '', reason: 'photo missing');
    final file = photo(name);
    expect(await read(), file.path);
    save(name, schema: 2);
    expect(await read(), '', reason: 'schema');
    for (final bad in [
      null,
      7,
      '',
      'avatar.png',
      '../profile/$name',
      '/etc/hostname',
      'avatar-1-2.jpg',
      '$name\n',
    ]) {
      save(bad);
      expect(await read(), '', reason: '$bad');
    }
    photo('avatar-1-1.png', []);
    save('avatar-1-1.png');
    expect(await read(), '', reason: 'empty');
    photo('avatar-2-2.png', List.filled(2 * 1024 * 1024 + 1, 0));
    save('avatar-2-2.png');
    expect(await read(), '', reason: 'too large');
    Link('${profile.path}/avatar-3-3.png').createSync(file.path);
    save('avatar-3-3.png');
    expect(await read(), '', reason: 'link');
    File('${profile.path}/profile.json').writeAsStringSync('{broken');
    expect(await read(), '', reason: 'not JSON');
    File('${profile.path}/profile.json').writeAsStringSync('x' * 70000);
    expect(await read(), '', reason: 'document too large');
  });

  test('Reads the name by itself, and refuses a bad one', () async {
    expect(await name(), '', reason: 'no folder');
    save('avatar-9-9.png', called: '  Ana Example ');
    expect(await name(), 'Ana Example', reason: 'also with its photo missing');
    for (final bad in [null, 7, '   ', 'two\nlines', 'x' * 201]) {
      save(null, called: bad);
      expect(await name(), '', reason: '$bad');
    }
    save(null, called: 'Ana', schema: 2);
    expect(await name(), '', reason: 'schema');
  });

  test('Follows a change of the name', () async {
    save(null, called: 'Ana');
    final seen = StreamIterator(DenialProfileReader(profile).watch());
    for (final next in ['Ana', 'Bea', '']) {
      if (next != 'Ana') save(null, called: next);
      expect(await seen.moveNext().timeout(const Duration(seconds: 5)), true);
      expect(seen.current.name, next);
    }
    await seen.cancel();
  });

  testWidgets('The name: typed here, in the profile, then the account', (
    t,
  ) async {
    final profiles = StreamController<DenialProfile>();
    addTearDown(profiles.close);
    final c = r.container(
      profile: profiles.stream,
      overrides: [
        startupEnvironmentProvider.overrideWithValue(
          StartupEnvironment(const {'USER': 'account'}),
        ),
      ],
    );
    addTearDown(c.dispose);
    await t.pumpWidget(r.app(c, SidebarPanel(services: r.Services())));
    await r.settle(t);
    final names = ['account', 'Ana', 'Mine', 'Sidebar'];
    List<String> shown() => [
      for (final n in names)
        if (find.text(n).evaluate().isNotEmpty) n,
    ];
    expect(shown(), isEmpty, reason: 'not known yet, so nothing flashes');
    profiles.add((name: '', photo: ''));
    await r.settle(t);
    expect(shown(), ['account']);
    profiles.add((name: 'Ana', photo: ''));
    await r.settle(t);
    expect(shown(), ['Ana']);
    c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(profileName.id, 'Mine');
    await r.settle(t);
    expect(shown(), ['Mine']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Without any name it says User, never Sidebar', (t) async {
    for (final env in [
      <String, String>{},
      {'USER': ''},
      {'USER': '  '},
    ]) {
      final c = r.container(
        profile: Stream.value((name: '', photo: '')),
        overrides: [
          startupEnvironmentProvider.overrideWithValue(StartupEnvironment(env)),
        ],
      );
      await t.pumpWidget(r.app(c, SidebarPanel(services: r.Services())));
      await r.settle(t);
      expect(find.text('User'), findsOneWidget, reason: '$env');
      expect(find.text('Sidebar'), findsNothing);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    }
  });

  test(
    'Follows changes, from before the folder exists, and never writes',
    () async {
      final seen = StreamIterator(
        DenialProfileReader(profile).watch().map((p) => p.photo),
      );
      Future<String> next() async {
        expect(await seen.moveNext().timeout(const Duration(seconds: 5)), true);
        return seen.current;
      }

      expect(await next(), '');
      expect(root.listSync(), isEmpty);
      final first = photo('avatar-1-1.png');
      save('avatar-1-1.png');
      expect(await next(), first.path);
      final second = photo('avatar-2-2.png');
      save('avatar-2-2.png');
      expect(await next(), second.path);
      save(null);
      expect(await next(), '');
      save('avatar-2-2.png');
      expect(await next(), second.path);
      profile.deleteSync(recursive: true);
      expect(await next(), '');
      await seen.cancel();
      expect(profile.existsSync(), false);
    },
  );

  testWidgets('Shows the photo, a set file first, and an icon on failure', (
    t,
  ) async {
    final photos = StreamController<DenialProfile>();
    addTearDown(photos.close);
    final c = r.container(profile: photos.stream);
    addTearDown(c.dispose);
    await t.pumpWidget(r.app(c, SidebarPanel(services: r.Services())));
    await r.settle(t);
    List<String> shown() => [
      for (final i in t.widgetList<Image>(find.byType(Image)))
        if (i.image case final FileImage f) f.file.path,
    ];
    expect(shown(), isEmpty);
    expect(find.byIcon(Icons.person), findsOneWidget);
    photos.add((name: '', photo: '${root.path}/missing.png'));
    await r.settle(t);
    expect(shown(), ['${root.path}/missing.png']);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await r.settle(t);
    expect(find.byIcon(Icons.person), findsOneWidget, reason: 'unreadable');
    c
        .read(shellSettingsProvider.notifier)
        .setPluginOption(avatar.id, '/synthetic/own.png');
    await r.settle(t);
    expect(shown(), ['/synthetic/own.png']);
    await t.pumpWidget(const SizedBox());
  });
}
