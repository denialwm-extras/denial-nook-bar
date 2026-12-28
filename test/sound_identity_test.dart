// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:licorice_nook_bar/level_slider.dart';
import 'package:licorice_nook_bar/sound_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const a = AppAudioStream(id: 11, name: 'Invented A', level: .5, muted: false);
const b = AppAudioStream(id: 22, name: 'Invented B', level: .5, muted: false);

class Streams extends AppAudioController {
  final log = <String>[];
  @override
  AppAudioState build() =>
      const AppAudioState(streams: [a, b], loading: false, error: null);
  void show(List<AppAudioStream> streams) =>
      state = state.copyWith(streams: streams);
  @override
  Future<void> refresh() async {}
  @override
  void setVolume(int id, double v) => log.add('set $id');
  @override
  void commitVolume(int id, double v) => log.add('commit $id');
}

AudioOutputDevice device(String name, int id, {bool active = true}) =>
    AudioOutputDevice(
      name: name,
      id: id,
      description: name,
      active: active,
      available: true,
    );

class Devices extends base.Devices {
  @override
  AudioDevicesState build() => AudioDevicesState(
    devices: [device('A', 1)],
    loading: false,
    changing: false,
    error: null,
  );
  void change() => state = state.copyWith(devices: [device('B', 2)]);
}

class Inputs extends base.Microphones {
  final log = <String>[];
  @override
  AudioInputState build() => AudioInputState(
    level: .5,
    muted: false,
    devices: [device('A', 1)],
    recordings: const [],
  );
  void change() => state = state!.copyWith(devices: [device('B', 2)]);
  @override
  void setLevel(double v) => log.add('set ${state!.devices.single.name}');
}

class Master extends r.Services {
  Master(this.current);
  final String Function() current;
  final log = <String>[];
  @override
  void beginVolumeInteraction() {}
  @override
  void setMuted(bool muted) {}
  @override
  void setVolume(double v) => log.add('set ${current()}');
  @override
  void commitVolume(double v) => log.add('commit ${current()}');
}

Finder level(String name) =>
    find.byWidgetPredicate((w) => w is LevelSlider && w.label == name);
void main() {
  setUpAll(base.loadReviewFonts);
  testWidgets(
    'SoundScreen drag A reorder remove A replace with B and continue',
    (t) async {
      final c = ProviderContainer(
        overrides: [
          ...base.contain(),
          audioDevicesProvider.overrideWith(base.Devices.new),
          appAudioProvider.overrideWith(Streams.new),
        ],
      );
      addTearDown(c.dispose);
      t.view.physicalSize = const Size(520, 960);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        r.app(
          c,
          Material(
            child: SoundScreen(
              services: r.Services(),
              input: false,
              onSettings: () {},
              onDone: () {},
            ),
          ),
        ),
      );
      await r.settle(t);
      final streams = c.read(appAudioProvider.notifier) as Streams;
      final hand = await t.startGesture(t.getCenter(level(a.name)));
      await hand.moveBy(const Offset(40, 0));
      await t.pump();
      expect(streams.log, isNotEmpty);
      streams.show([b, a]);
      await t.pump();
      await hand.moveBy(const Offset(25, 0));
      await t.pump();
      streams.show([b]);
      await t.pump();
      await hand.moveBy(const Offset(25, 0));
      await t.pump();
      await hand.up();
      await r.settle(t);
      expect(streams.log.where((line) => line.endsWith('22')), isEmpty);
      expect(streams.log.where((line) => line == 'commit 11'), hasLength(1));
      expect(find.byType(CompositedTransformFollower), findsNothing);
      await t.drag(level(b.name), const Offset(-40, 0));
      await t.pump();
      expect(streams.log.where((line) => line == 'commit 22'), hasLength(1));
      expect(t.takeException(), null);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final input in [false, true]) {
    testWidgets(
      'SoundScreen default ${input ? 'microphone' : 'output'} changes during pointer sequence',
      (t) async {
        final c = ProviderContainer(
          overrides: [
            ...base.contain(),
            audioDevicesProvider.overrideWith(Devices.new),
            appAudioProvider.overrideWith(Streams.new),
            microphonesProvider.overrideWith(Inputs.new),
          ],
        );
        addTearDown(c.dispose);
        final services = Master(
          () => c.read(audioDevicesProvider).activeDevice!.name,
        );
        await t.pumpWidget(
          r.app(
            c,
            Material(
              child: SoundScreen(
                services: services,
                input: input,
                onSettings: () {},
                onDone: () {},
              ),
            ),
          ),
        );
        await r.settle(t);
        final f = level(input ? 'Microphone' : 'All sound');
        final hand = await t.startGesture(t.getCenter(f));
        await hand.moveBy(const Offset(40, 0));
        await t.pump();
        final microphone = input
            ? c.read(microphonesProvider.notifier) as Inputs
            : null;
        final log = input ? microphone!.log : services.log;
        expect(log, contains('set A'));
        if (input) {
          microphone!.change();
        } else {
          (c.read(audioDevicesProvider.notifier) as Devices).change();
        }
        await t.pump();
        await hand.moveBy(const Offset(40, 0));
        await t.pump();
        await hand.up();
        await r.settle(t);
        expect(log.where((line) => line.endsWith('B')), isEmpty);
        expect(find.byType(CompositedTransformFollower), findsNothing);
        await t.drag(f, const Offset(-40, 0));
        await t.pump();
        expect(log, contains('set B'));
        if (!input) expect(log, contains('commit B'));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
