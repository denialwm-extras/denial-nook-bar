// SPDX-License-Identifier: GPL-3.0-only
/// A capture without its buttons: the files, the programs, the folder dialog
/// and the notification. The programs are scripts of these tests, and the bus
/// is a private one. Nothing reads the screen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:dbus/dbus.dart';
import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/capture_notice.dart';
import 'package:licorice_nook_bar/capture_tools.dart';
import 'package:licorice_nook_bar/folder_portal.dart';
import 'package:licorice_nook_bar/options.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:licorice_nook_bar/wayland_socket.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'panel_test.dart' as r;

const colors = RegionColors(
  cover: Color(0x8c000000),
  border: Color(0xffffb4a8),
);

Matcher problem(CaptureProblem problem) => throwsA(
  isA<CaptureException>().having((e) => e.problem, 'problem', problem),
);

late Directory home;
List<String> names([String folder = 'Pictures/Screenshots']) {
  final directory = Directory('${home.path}/$folder');
  if (!directory.existsSync()) return [];
  return [for (final f in directory.listSync()) f.path.split('/').last]..sort();
}

/// A program of this test. It writes its arguments and display to `NAME.log`.
String program(String name, String body) {
  final file = File('${home.path}/$name');
  file.writeAsStringSync(
    '#!/bin/sh\n'
    '{ echo "\$WAYLAND_DISPLAY"; printf "%s\\n" "\$@"; } > "${file.path}.log"\n'
    '$body\n',
  );
  Process.runSync('/bin/chmod', ['+x', file.path]);
  return file.path;
}

List<String> given(String name) =>
    File('${home.path}/$name.log').readAsLinesSync();

/// Prints a small whole PNG.
final printPng =
    "printf '${[for (final b in pngBytes) '\\${b.toRadixString(8).padLeft(3, '0')}'].join()}'";

ScreenshotTools tools({
  String? grim,
  String? slurp,
  Duration patience = const Duration(seconds: 15),
}) => ScreenshotTools(
  const {'WAYLAND_DISPLAY': 'wayland-test'},
  grim: grim ?? '/nonexistent/grim',
  slurp: slurp ?? '/nonexistent/slurp',
  patience: patience,
  proc: '/nonexistent',
);

ProviderContainer scene(CaptureWorld world) {
  final c = r.container(
    capture: world,
    paths: RuntimePaths(environment: {'HOME': home.path}),
    overrides: [
      captureClockProvider.overrideWithValue(
        () => DateTime(2030, 1, 2, 3, 4, 5),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> shoot(ProviderContainer c, {String? monitor = 'DP-1'}) => c
    .read(captureProvider.notifier)
    .screenshot(monitor: monitor, colors: colors);

void save(ProviderContainer c, String id, Object value) =>
    c.read(shellSettingsProvider.notifier).setPluginOption(id, value);

/// The portal's folder dialog and the notifications, on a bus of our own.
class Desktop extends DBusObject {
  Desktop(super.path, this.answer);

  /// Runs with the request's path, once a method was called.
  final FutureOr<DBusMethodResponse> Function(Desktop, DBusMethodCall) answer;
  final calls = <DBusMethodCall>[];
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    calls.add(call);
    return answer(this, call);
  }
}

class Bus {
  late final DBusServer server;
  late final DBusClient service;
  late final DBusAddress address;
  static Future<Bus> start(String name, List<DBusObject> objects) async {
    final bus = Bus();
    bus.server = DBusServer();
    bus.address = await bus.server.listenAddress(
      DBusAddress.unix(path: '${home.path}/bus'),
    );
    bus.service = DBusClient(bus.address);
    await bus.service.requestName(name);
    for (final object in objects) {
      await bus.service.registerObject(object);
    }
    addTearDown(() async {
      await bus.service.close();
      await bus.server.close();
    });
    return bus;
  }

  DBusClient connect() => DBusClient(address, introspectable: false);
}

void main() {
  setUp(() => home = Directory.systemTemp.createTempSync('sidebar-shot'));
  tearDown(() {
    sidebar
      ..held = false
      ..close();
    home.deleteSync(recursive: true);
  });

  group('Files', () {
    test('The usual folder is the one this system uses for pictures', () async {
      final paths = RuntimePaths(environment: {'HOME': home.path});
      expect(
        await defaultScreenshotFolder(paths),
        '${home.path}/Pictures/Screenshots',
      );
      File('${paths.configHome}/user-dirs.dirs')
        ..createSync(recursive: true)
        ..writeAsStringSync('XDG_PICTURES_DIR="\$HOME/Imagens"\n');
      expect(
        await defaultScreenshotFolder(paths),
        '${home.path}/Imagens/Screenshots',
      );
    });
    test(
      'A name that is taken gets a number, and nothing is replaced',
      () async {
        File('${home.path}/a.png').writeAsStringSync('first');
        for (final (i, name) in ['a-2.png', 'a-3.png'].indexed) {
          final file = await reserveTemporary(home.path);
          await file.writeAsString('new $i');
          final saved = await publish(file, stem: 'a', extension: 'png');
          expect(saved, '${home.path}/$name');
          expect(File(saved).readAsStringSync(), 'new $i');
        }
        expect(File('${home.path}/a.png').readAsStringSync(), 'first');
        expect(names('.'), ['a-2.png', 'a-3.png', 'a.png']);
      },
    );
    test('A missing, relative or closed folder is refused', () async {
      await expectLater(
        reserveTemporary('${home.path}/gone'),
        problem(CaptureProblem.folder),
      );
      await expectLater(
        reserveTemporary('Pictures'),
        problem(CaptureProblem.folder),
      );
      final closed = Directory('${home.path}/closed')..createSync();
      Process.runSync('/bin/chmod', ['500', closed.path]);
      addTearDown(() => Process.runSync('/bin/chmod', ['700', closed.path]));
      await expectLater(
        reserveTemporary(closed.path),
        problem(CaptureProblem.folder),
      );
      expect(await folderWorks(closed.path), false);
      expect(await folderWorks(home.path), true);
      expect(names('.'), ['closed'], reason: 'the check leaves nothing');
    });
    test('A full disk is told apart from another failure', () async {
      expect(await storageFull(File('/dev/full')), true);
      final file = File('${home.path}/x')..createSync();
      expect(await storageFull(file), false);
    });
    test('Only a PNG with its end counts', () async {
      final file = File('${home.path}/x');
      for (final (bytes, whole) in [
        (pngBytes, true),
        (pngBytes.sublist(0, 12), false),
        (pngBytes.sublist(0, pngBytes.length - 1), false),
        (<int>[], false),
      ]) {
        file.writeAsBytesSync(bytes);
        expect(await completePng(file), whole);
      }
    });
  });

  group('Display', () {
    test('Is the socket this process listens on, before any other', () async {
      final proc = '${home.path}/proc';
      File('$proc/net/unix')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          'Num       RefCount Protocol Flags    Type St Inode Path\n'
          '0000: 00000002 00000000 00010000 0001 01 111 /run/user/7/wayland-0\n'
          '0000: 00000002 00000000 00010000 0001 01 222 /run/user/7/wayland-3\n'
          '0000: 00000003 00000000 00000000 0001 03 333 /run/user/7/wayland-4\n'
          '0000: 00000002 00000000 00010000 0001 01 444 /other/wayland-5\n',
        );
      final fds = Directory('$proc/self/fd')..createSync(recursive: true);
      const environment = {
        'XDG_RUNTIME_DIR': '/run/user/7',
        'WAYLAND_DISPLAY': 'wayland-9',
      };
      Future<String?> read([Map<String, String> env = environment]) =>
          waylandDisplay(env, proc: proc);
      Link('${fds.path}/3').createSync('/dev/null');
      Link('${fds.path}/4').createSync('socket:[333]');
      Link('${fds.path}/5').createSync('socket:[444]');
      expect(await read(), 'wayland-9', reason: 'none of ours listens');
      expect(await read({'XDG_RUNTIME_DIR': '/run/user/7'}), null);
      Link('${fds.path}/6').createSync('socket:[222]');
      expect(await read(), 'wayland-3');
    });
  });

  group('Programs', () {
    test(
      'grim gets the monitor or the area, and the file, as they are',
      () async {
        final grim = program(
          'grim',
          'for last; do :; done; $printPng > "\$last"',
        );
        final file = await reserveTemporary(home.path);
        final shots = tools(grim: grim);
        await shots.shoot(const ScreenPart.monitor(r'DP 1; $(x)'), file);
        expect(given('grim'), [
          'wayland-test',
          '-t',
          'png',
          '-o',
          r'DP 1; $(x)',
          file.path,
        ]);
        await shots.shoot(const ScreenPart.region('-5,0 30x40'), file);
        expect(given('grim').sublist(3), ['-g', '-5,0 30x40', file.path]);
        expect(await completePng(file), true);
      },
    );
    test('A failure says what went wrong', () async {
      Future<void> run(String body, {Duration? patience}) async => tools(
        grim: program('grim', body),
        patience: patience ?? const Duration(seconds: 15),
      ).shoot(const ScreenPart.monitor('A'), await reserveTemporary(home.path));
      await expectLater(run('exit 1'), problem(CaptureProblem.screen));
      await expectLater(run('exit 0'), problem(CaptureProblem.write));
      await expectLater(
        run('echo "No space left on device" >&2; exit 1'),
        problem(CaptureProblem.full),
      );
      final watch = Stopwatch()..start();
      await expectLater(
        run('exec sleep 30', patience: const Duration(milliseconds: 200)),
        problem(CaptureProblem.screen),
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
      await expectLater(
        tools().shoot(
          const ScreenPart.monitor('A'),
          File('${home.path}/never'),
        ),
        problem(CaptureProblem.missing),
      );
    });
    test('A drag gives an area; Escape and a click give none', () async {
      Future<String?> drag(String body) =>
          tools(slurp: program('slurp', body)).selectRegion(colors);
      expect(await drag('echo "-100,20 300x200"'), '-100,20 300x200');
      expect(given('slurp'), [
        'wayland-test',
        '-b',
        '#0000008c',
        '-s',
        '#00000000',
        '-c',
        '#ffb4a8ff',
        '-w',
        '2',
        '-f',
        '%x,%y %wx%h',
      ]);
      expect(await drag('echo "10,10 1x1"'), null);
      expect(await drag('echo "10,10 300x2"'), null);
      expect(await drag('echo "10,10 4x4"'), '10,10 4x4');
      expect(await drag('echo "selection cancelled" >&2; exit 1'), null);
      await expectLater(
        drag('echo "no display" >&2; exit 1'),
        problem(CaptureProblem.screen),
      );
      await expectLater(drag('echo what'), problem(CaptureProblem.screen));
    });
    test('Cancel and dispose end the selection', () async {
      for (final end in <void Function(ScreenshotTools)>[
        (t) => t.cancelSelection(),
        (t) => t.dispose(),
      ]) {
        final slurp = program(
          'slurp',
          // As Denial starts it.
          'exec env --block-signal=INT,TERM --ignore-signal=INT sleep 30',
        );
        final log = File('$slurp.log');
        if (log.existsSync()) log.deleteSync();
        final shots = tools(slurp: slurp);
        final chosen = shots
            .selectRegion(colors)
            .then<Object?>((v) => v, onError: (Object e) => e);
        while (!log.existsSync()) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        end(shots);
        final result = await chosen.timeout(const Duration(seconds: 5));
        expect(result, anyOf(isNull, isA<CaptureException>()));
      }
    });
  });

  group('A screenshot', () {
    test('Is taken only after the panel left, and then told', () async {
      final world = CaptureWorld();
      final c = scene(world);
      sidebar.open(1);
      await shoot(c);
      expect(world.calls, ['clear', 'hide', 'shoot DP-1']);
      expect(names(), ['Screenshot_2030-01-02_03-04-05.png']);
      final notice = world.notices.single;
      expect(
        (notice.title, notice.detail, notice.action),
        (
          'Screenshot saved',
          'Screenshot_2030-01-02_03-04-05.png',
          'Open folder',
        ),
      );
      expect(notice.length, const Duration(seconds: 3));
      notice.onAction!();
      expect(world.calls.last, 'open ${home.path}/Pictures/Screenshots');
      expect((sidebar.opened, sidebar.held), (false, false));
      expect(c.read(captureProvider).busy, false);

      await shoot(c);
      expect(names(), [
        'Screenshot_2030-01-02_03-04-05-2.png',
        'Screenshot_2030-01-02_03-04-05.png',
      ]);
      save(c, screenshotNotice.id, false);
      await shoot(c);
      expect(names().length, 3);
      expect(world.notices.length, 2, reason: 'turned off');
    });
    test('Of a region is what was dragged, on any monitor', () async {
      final world = CaptureWorld()..area = '-300,40 500x60';
      final c = scene(world);
      c.read(captureProvider.notifier).choose(CaptureArea.region);
      expect(world.calls, isEmpty, reason: 'choosing takes nothing');
      await shoot(c, monitor: null);
      expect(world.calls, [
        'clear',
        'hide',
        'select',
        'hide',
        'shoot -300,40 500x60',
      ]);
      expect(names().length, 1);
    });
    test('Leaves nothing when the selection is cancelled', () async {
      final world = CaptureWorld()..area = null;
      final c = scene(world);
      save(c, screenshotArea.id, CaptureArea.region.name);
      await shoot(c);
      world.selection = Completer();
      final waiting = shoot(c);
      while (c.read(captureProvider).step != CaptureStep.selecting) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(sidebar.held, false, reason: 'it can be opened to cancel');
      await shoot(c);
      c.read(captureProvider.notifier).cancelSelection();
      await waiting;
      expect(world.calls.where((c) => c == 'select').length, 2);
      expect(names(), isEmpty);
      expect(world.notices, isEmpty);
      expect(c.read(captureProvider).problem, null);
      expect(c.read(captureProvider).busy, false);
    });
    test('Is not taken with the panel in it, nor of an unknown one', () async {
      final world = CaptureWorld()..leaves = () async => false;
      final c = scene(world);
      await shoot(c);
      expect(world.notices.single.detail, CaptureProblem.panel.detail);
      world.leaves = null;
      await shoot(c, monitor: null);
      expect(world.notices.last.detail, CaptureProblem.screen.detail);
      expect(world.calls.where((c) => c.startsWith('shoot')), isEmpty);
      expect(names(), isEmpty);
    });
    test('Holds the panel closed while it is read', () async {
      final world = CaptureWorld();
      final c = scene(world);
      final held = <bool>[];
      world.write = (file) async {
        sidebar.open(1);
        sidebar.openCapture(1);
        held.add(sidebar.opened);
        await file.writeAsBytes(pngBytes);
      };
      await shoot(c);
      expect(held, [false]);
      sidebar.open(1);
      expect(sidebar.opened, true);
    });
    test('Says so before the panel leaves when the folder is gone', () async {
      final world = CaptureWorld();
      final c = scene(world);
      final gone = '${home.path}/gone';
      save(c, screenshotFolder.id, gone);
      sidebar.open(1);
      await shoot(c);
      expect(c.read(captureProvider).problem, CaptureProblem.folder);
      expect(world.calls, isEmpty);
      expect(world.notices, isEmpty);
      expect(sidebar.opened, true);
      expect(Directory(gone).existsSync(), false);
      expect(
        c.read(shellSettingsProvider).plugins.values[screenshotFolder.id],
        gone,
      );
      world.grim = false;
      c.invalidate(captureProgramsProvider);
      await shoot(c);
      expect(c.read(captureProvider).problem, CaptureProblem.missing);
    });
    test('That fails is told with a way to the folder', () async {
      final world = CaptureWorld();
      final c = scene(world);
      for (final wrong in [CaptureProblem.write, CaptureProblem.full]) {
        world.write = (_) async => throw CaptureException(wrong);
        sidebar.open(1);
        await shoot(c);
        final notice = world.notices.last;
        expect(
          (notice.title, notice.detail, notice.failed),
          (wrong.title, wrong.detail, true),
        );
        expect(notice.action, 'Choose folder');
        notice.onAction!();
        expect((sidebar.opened, sidebar.atCapture), (true, true));
        expect(names(), isEmpty);
      }
      world.write = (_) async => throw StateError('unforeseen');
      await shoot(c);
      expect(world.notices.last.detail, CaptureProblem.screen.detail);
      expect((c.read(captureProvider).busy, sidebar.held), (false, false));
      world.write = null;
      await shoot(c);
      expect(c.read(captureProvider).problem, null);
    });
    test('Is dropped without a trace when the plugin goes away', () async {
      final world = CaptureWorld();
      final c = scene(world);
      final reading = Completer<void>(), finish = Completer<void>();
      world.write = (file) async {
        reading.complete();
        await finish.future;
      };
      final shot = shoot(c);
      await reading.future;
      c.dispose();
      finish.complete();
      await shot;
      expect(sidebar.held, false);
      expect(names(), isEmpty);
      expect(world.notices, isEmpty);
    });
  });

  group('The folder', () {
    test(
      'Is checked, kept on Cancel, and typed only after a failure',
      () async {
        final world = CaptureWorld()..dialog = Completer();
        final c = scene(world);
        final control = c.read(captureProvider.notifier);
        Object? kept() =>
            c.read(shellSettingsProvider).plugins.values[screenshotFolder.id];
        sidebar.open(1);
        var asked = control.chooseFolder();
        while (sidebar.opened) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(world.asked, '${home.path}/Pictures/Screenshots');
        expect(c.read(captureProvider).picking, true);
        await shoot(c);
        expect(world.calls, ['pick'], reason: 'one thing at a time');
        control.cancelPicker();
        await asked;
        expect(kept(), null);
        expect((sidebar.opened, sidebar.atCapture), (true, true));

        final chosen = Directory('${home.path}/Ação & más')..createSync();
        world.dialog = Completer()..complete(chosen.path);
        asked = control.chooseFolder();
        await asked;
        expect(kept(), chosen.path);
        expect(c.read(captureProvider).portalFailed, false);

        world.dialog = null;
        await control.chooseFolder();
        expect(c.read(captureProvider).portalFailed, true);
        expect(await control.saveFolder('~/gone'), false);
        expect(c.read(captureProvider).problem, CaptureProblem.folder);
        expect(kept(), chosen.path);
        Directory('${home.path}/typed').createSync();
        expect(await control.saveFolder(' ~/typed/ '), true);
        expect(kept(), '${home.path}/typed');
        expect(c.read(captureProvider).portalFailed, false);
        expect(c.read(captureProvider).problem, null);
      },
    );
  });

  group('The folder dialog', () {
    const portal = 'org.freedesktop.portal.Desktop';
    final path = DBusObjectPath('/org/freedesktop/portal/desktop');

    /// Answers with [code] and [uris], at a path of its own when [old].
    Future<(Bus, Desktop)> start({
      int code = 0,
      List<String> uris = const [],
      bool old = false,
      bool silent = false,
    }) async {
      final object = Desktop(path, (self, call) async {
        final options = call.values[2].asStringVariantDict();
        final token = options['handle_token']!.asString();
        final sender = call.sender!.substring(1).replaceAll('.', '_');
        final handle = DBusObjectPath(
          old
              ? '/org/freedesktop/portal/desktop/request/other'
              : '${path.value}/request/$sender/$token',
        );
        final request = Desktop(handle, (_, _) => DBusMethodSuccessResponse());
        await self.client!.registerObject(request);
        if (!silent) {
          await request.emitSignal(
            'org.freedesktop.portal.Request',
            'Response',
            [
              DBusUint32(code),
              DBusDict.stringVariant({'uris': DBusArray.string(uris)}),
            ],
          );
        }
        return DBusMethodSuccessResponse([handle]);
      });
      return (await Bus.start(portal, [object]), object);
    }

    test('Asks for one folder, starting at the current one', () async {
      for (final old in [false, true]) {
        final chosen = Uri.file('${home.path}/Ação & más 100%').toString();
        final (bus, object) = await start(uris: [chosen], old: old);
        final picker = PortalFolderPicker(bus.connect);
        expect(
          await picker.pick(current: home.path, onAsked: () {}),
          '${home.path}/Ação & más 100%',
        );
        final call = object.calls.single;
        expect(
          (call.interface, call.name),
          ('org.freedesktop.portal.FileChooser', 'OpenFile'),
        );
        final options = call.values[2].asStringVariantDict();
        expect(options['directory']!.asBoolean(), true);
        expect(options['current_folder']!.asByteArray(), [
          ...utf8.encode(home.path),
          0,
        ]);
        await bus.service.close();
        await bus.server.close();
      }
    });
    test('Cancelling is not a failure', () async {
      final (bus, _) = await start(code: 1);
      final picker = PortalFolderPicker(bus.connect);
      expect(await picker.pick(current: '/gone', onAsked: () {}), null);
    });
    test('A failure, a remote folder and no portal are failures', () async {
      final (bus, _) = await start(uris: ['smb://host/share']);
      await expectLater(
        PortalFolderPicker(bus.connect).pick(current: '/', onAsked: () {}),
        throwsA(isA<PortalException>()),
      );
      await bus.service.releaseName(portal);
      await expectLater(
        PortalFolderPicker(bus.connect).pick(current: '/', onAsked: () {}),
        throwsA(isA<PortalException>()),
      );
      await expectLater(
        PortalFolderPicker(
          () => DBusClient(DBusAddress.unix(path: '${home.path}/none')),
        ).pick(current: '/', onAsked: () {}),
        throwsA(isA<PortalException>()),
      );
    });
    test('Can be taken back, and ends when the portal does', () async {
      final (bus, _) = await start(silent: true);
      final picker = PortalFolderPicker(bus.connect);
      final asked = Completer<void>();
      final answer = picker.pick(current: '/', onAsked: asked.complete);
      await asked.future;
      picker.cancel();
      expect(await answer, null);

      final again = Completer<void>();
      final second = picker.pick(current: '/', onAsked: again.complete);
      final failed = expectLater(second, throwsA(isA<PortalException>()));
      await again.future;
      await bus.service.releaseName(portal);
      await failed.timeout(const Duration(seconds: 5));
    });
  });

  group('The notification', () {
    const name = 'org.freedesktop.Notifications';
    final path = DBusObjectPath('/org/freedesktop/Notifications');
    test('Has its text, its length and one button', () async {
      final object = Desktop(
        path,
        (_, call) => DBusMethodSuccessResponse([
          if (call.name == 'Notify') const DBusUint32(7),
        ]),
      );
      final bus = await Bus.start(name, [object]);
      final notices = DesktopCaptureNotices(bus.connect);
      final pressed = Completer<void>();
      var presses = 0;
      expect(
        await notices.show(
          title: 'Screenshot saved',
          detail: 'a.png',
          length: const Duration(seconds: 3),
          action: 'Open folder',
          onAction: () {
            presses++;
            pressed.complete();
          },
        ),
        true,
      );
      final values = object.calls.single.values;
      expect(values[3].asString(), 'Screenshot saved');
      expect(values[4].asString(), 'a.png');
      expect(values[5].asStringArray(), ['open', 'Open folder']);
      expect(values[7].asInt32(), 3000);
      await object.emitSignal(name, 'ActionInvoked', [
        const DBusUint32(6),
        const DBusString('open'),
      ]);
      await object.emitSignal(name, 'ActionInvoked', [
        const DBusUint32(7),
        const DBusString('open'),
      ]);
      await pressed.future.timeout(const Duration(seconds: 5));
      expect(presses, 1, reason: 'the other one was not ours');
      await notices.clear();
      expect(object.calls.last.name, 'CloseNotification');
      expect(object.calls.last.values.single.asUint32(), 7);
      await notices.clear();
      expect(object.calls.length, 2);
    });
    test('That cannot be shown does not fail the capture', () async {
      final bus = await Bus.start('test.other', []);
      final notices = DesktopCaptureNotices(bus.connect);
      expect(
        await notices.show(
          title: 'x',
          detail: 'y',
          length: const Duration(seconds: 3),
        ),
        false,
      );
    });
  });
}
