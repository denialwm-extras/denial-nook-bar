// SPDX-License-Identifier: GPL-3.0-only
/// A capture that is over but still being told about, beside the next one.
library;

import 'dart:async';
import 'dart:io';

import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/capture_files.dart';
import 'package:licorice_nook_bar/options.dart';
import 'package:licorice_nook_bar/recorder.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_test.dart' as t;
import 'fakes.dart';
import 'recording_test.dart' show Scene, until;

/// The first notification takes as long as the test wants.
class Slow extends CaptureWorld {
  final gate = Completer<void>();
  bool first = true;
  @override
  Future<bool> show({
    required String title,
    required String detail,
    required Duration length,
    bool failed = false,
    String? action,
    void Function()? onAction,
  }) async {
    if (first) {
      first = false;
      await gate.future;
    }
    return super.show(
      title: title,
      detail: detail,
      length: length,
      failed: failed,
      action: action,
      onAction: onAction,
    );
  }
}

/// Lists the sources only when the test says so.
class LateSources extends CaptureWorld {
  Completer<List<AudioSource>?>? late;
  bool listed = false;
  @override
  Future<List<AudioSource>?> sources() {
    if (late == null) return super.sources();
    listed = true;
    return late!.future;
  }
}

void main() {
  for (final fails in [false, true]) {
    test('A late notice of one capture leaves the next one alone, '
        'the first ${fails ? 'failed' : 'saved'}', () async {
      t.home = Directory.systemTemp.createTempSync('sidebar-race');
      addTearDown(() => t.home.deleteSync(recursive: true));
      final world = Slow();
      if (fails) {
        world.write = (_) =>
            throw const CaptureException(CaptureProblem.screen);
      }
      final c = t.scene(world);
      final one = t.shoot(c);
      await until(() => !world.first);
      final reading = Completer<void>(), go = Completer<void>();
      world.write = (f) async {
        reading.complete();
        await go.future;
        await f.writeAsBytes(pngBytes, mode: FileMode.writeOnlyAppend);
      };
      final two = t.shoot(c);
      await reading.future;
      world.gate.complete();
      await one;
      final parts = t.names().where((n) => n.endsWith('.part')).length;
      final (held, step) = (sidebar.held, c.read(captureProvider).step);
      go.complete();
      await two;
      expect((parts, held, step), (1, true, CaptureStep.saving));
      expect(t.names(), hasLength(fails ? 1 : 2));
      expect(world.notices.last.title, 'Screenshot saved');
      expect(sidebar.held, false);
    });
  }

  test('A screenshot that ends while a recording starts leaves the panel '
      'away', () async {
    final world = Slow();
    final s = Scene(world);
    final shot = s.c
        .read(captureProvider.notifier)
        .screenshot(monitor: 'out1', colors: t.colors);
    await until(() => !world.first);
    world.begin = (_) {};
    final whole = s.start();
    await until(() => world.runs.isNotEmpty);
    expect((s.state.step, sidebar.held), (RecordingStep.starting, true));
    world.gate.complete();
    await shot;
    sidebar.open(1);
    expect((sidebar.held, sidebar.opened), (true, false));
    world.runs.single.file.writeAsBytesSync(mp4Start);
    await s.reach(RecordingStep.recording);
    expect(sidebar.held, false);
    s.control.stop();
    await whole;
    expect(world.notices.last.title, 'Recording saved');
  });

  test('What an ended recording still hears does not end the next', () async {
    final world = LateSources();
    final s = Scene(world)
      ..save(recordMicrophone.id, true)
      ..save(recordMicrophoneSource.id, 'test.headset');
    final (one,) = await s.recording();
    final late = world.late = Completer();
    await until(() => world.listed);
    s.control.stop();
    await one;
    world.late = null;
    final (two,) = await s.recording();
    late.complete(const []);
    world.runs.first.fill();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.state.step, RecordingStep.recording);
    s.control.stop();
    await two;
    expect(world.notices.last.title, 'Recording saved');
  });
}
