// SPDX-License-Identifier: GPL-3.0-only
/// The second card: brightness, volume and microphone. Each slider follows
/// only its own level, so that moving one builds nothing else.
library;

import 'package:denial_flutter_sdk/services.dart' show ShellServices;
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'level_slider.dart';
import 'panel_area.dart';
import 'sound_screen.dart';

class LevelsCard extends StatelessWidget {
  const LevelsCard({super.key, required this.services, this.monitorId});
  final ShellServices services;
  final int? monitorId;
  @override
  Widget build(BuildContext context) => SidebarCard(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    child: Column(
      children: [
        _Brightness(monitorId),
        _Volume(services),
        const _Microphone(),
      ],
    ),
  );
}

class _Brightness extends ConsumerWidget {
  const _Brightness(this.monitorId);
  final int? monitorId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(
      displayLayoutProvider.select((layout) => outputOf(layout, monitorId)),
    );
    final level = ref.watch(
      displayBrightnessProvider.select((s) => s.levels[output?.monitorId]),
    );
    final control = ref.read(displayBrightnessProvider.notifier);
    return LevelSlider(
      label: 'Brightness',
      interactionKey: (output?.monitorId, output?.name),
      value: level,
      icon: Icons.light_mode_outlined,
      reason: 'This display has no brightness control',
      onChanged: output == null ? null : (v) => control.setLevel(output, v),
      onCommit: output == null ? null : (v) => control.commitLevel(output, v),
    );
  }
}

class _Volume extends ConsumerWidget {
  const _Volume(this.services);
  final ShellServices services;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sound = ref.watch(services.volumeAvailable);
    final muted = ref.watch(services.muted);
    final target = ref.watch(audioDevicesProvider.select(outputIdentity));
    final container = ProviderScope.containerOf(context, listen: false);
    void toTarget(VoidCallback change) {
      if (sameAudioTarget(container, target)) change();
    }

    return LevelSlider(
      label: 'Volume',
      interactionKey: target,
      value: sound ? ref.watch(services.volume) : null,
      icon: muted ? Icons.volume_off : Icons.volume_up,
      muted: muted,
      reason: sound ? null : 'No sound output',
      onStart: () => toTarget(() {
        services.beginVolumeInteraction();
        if (muted) services.setMuted(false);
      }),
      onChanged: (v) => toTarget(() => services.setVolume(v)),
      onCommit: (v) => toTarget(() => services.commitVolume(v)),
    );
  }
}

class _Microphone extends ConsumerWidget {
  const _Microphone();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mic = ref.watch(microphonesProvider);
    final control = ref.read(microphonesProvider.notifier);
    final target = inputIdentity(mic);
    final container = ProviderScope.containerOf(context, listen: false);
    void toTarget(VoidCallback change) {
      if (sameAudioTarget(container, target, input: true)) change();
    }

    return LevelSlider(
      label: 'Microphone',
      interactionKey: target,
      value: mic?.level,
      icon: mic?.muted ?? true ? Icons.mic_off : Icons.mic,
      muted: mic?.muted ?? false,
      reason: mic == null ? 'No microphone' : null,
      onStart: () => toTarget(() {
        if (mic?.muted ?? false) control.setMuted(false);
      }),
      onChanged: (v) => toTarget(() => control.setLevel(v)),
    );
  }
}
