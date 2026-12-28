// SPDX-License-Identifier: GPL-3.0-only
/// A slow "Recording saved" beside the next recording or screenshot.
library;

import 'dart:async';
import 'dart:io';

import 'package:licorice_nook_bar/capture_controller.dart';
import 'package:licorice_nook_bar/recording_controller.dart';
import 'package:licorice_nook_bar/state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_race_test.dart' show Slow;
import 'capture_test.dart' as t;
import 'fakes.dart';
import 'recording_test.dart' show Scene, until;

void main() {
  for (final fails in [false, true]) {
    test('A late notice of a recording leaves the next one alone, '
        'the first ${fails ? 'cut off' : 'saved'}', () async {
      final world = Slow();
      final s = Scene(world);
      final (one,) = await s.recording();
      if (fails) {
        world.runs.single.end(code: 137);
      } else {
        s.control.stop();
      }
      await until(() => !world.first);
      final (two,) = await s.recording();
      final file = world.runs.last.file;
      world.gate.complete();
      await one;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(s.state.step, RecordingStep.recording);
      expect(file.existsSync(), true);
      s.control.stop();
      await two;
      expect(world.notices.last.title, 'Recording saved');
      expect(file.existsSync(), true);
    });
  }

  test('A late notice of a recording leaves a screenshot alone', () async {
    final world = Slow();
    final s = Scene(world);
    final (one,) = await s.recording();
    s.control.stop();
    await until(() => !world.first);
    final reading = Completer<File>(), go = Completer<void>();
    world.write = (f) async {
      reading.complete(f);
      await go.future;
      await f.writeAsBytes(pngBytes, mode: FileMode.writeOnlyAppend);
    };
    final shot = s.c
        .read(captureProvider.notifier)
        .screenshot(monitor: 'out1', colors: t.colors);
    final part = await reading.future;
    world.gate.complete();
    await one;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      (part.existsSync(), sidebar.held, s.c.read(captureProvider).step),
      (true, true, CaptureStep.saving),
    );
    go.complete();
    await shot;
    expect(world.notices.last.title, 'Screenshot saved');
    expect(sidebar.held, false);
  });
}
