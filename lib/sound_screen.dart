// SPDX-License-Identifier: GPL-3.0-only
/// Sound: which device plays or records, and how loud each app is.
library;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart' show ShellServices;
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'level_slider.dart';

// Public audio commands address the current default output/input. Unlike app
// streams they accept no device ID. Never finish an old gesture on a new default.
Object outputIdentity(AudioDevicesState state) =>
    (state.activeDevice?.id, state.activeDevice?.name);
Object inputIdentity(AudioInputState? state) {
  final active = state?.devices.where((d) => d.active).firstOrNull;
  return (active?.id, active?.name);
}

bool sameAudioTarget(
  ProviderContainer container,
  Object expected, {
  bool input = false,
}) {
  try {
    return expected ==
        (input
            ? inputIdentity(container.read(microphonesProvider))
            : outputIdentity(container.read(audioDevicesProvider)));
  } on StateError {
    // The whole provider scope, rather than just the panel, has gone away.
    return false;
  }
}

class SoundScreen extends ConsumerStatefulWidget {
  const SoundScreen({
    super.key,
    required this.services,
    required this.input,
    required this.onSettings,
    required this.onDone,
  });
  final ShellServices services;

  /// Starts on what records.
  final bool input;
  final VoidCallback onSettings;
  final VoidCallback onDone;
  @override
  ConsumerState<SoundScreen> createState() => _SoundScreenState();
}

class _SoundScreenState extends ConsumerState<SoundScreen> {
  late bool input = widget.input;

  /// The app whose list of outputs is open.
  int? routing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(audioDevicesProvider.notifier).refresh();
      ref.read(appAudioProvider.notifier).refresh();
    });
  }

  Widget heading(String label, double? value, bool muted, Widget button) =>
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Expanded(
              child: EllipsisText(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              value == null
                  ? 'Unavailable'
                  : muted
                  ? 'Muted'
                  : '${(value * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 4),
            button,
          ],
        ),
      );

  Widget mute(
    String what,
    bool muted,
    VoidCallback? onTap, {
    bool mic = false,
  }) => RoundButton(
    mic
        ? muted
              ? Icons.mic_off
              : Icons.mic
        : muted
        ? Icons.volume_off
        : Icons.volume_up,
    '${muted ? 'Unmute' : 'Mute'} $what',
    onTap,
    size: 32,
    iconSize: 18,
    toggled: muted,
  );

  Widget deviceRow(
    AudioOutputDevice device, {
    required bool enabled,
    required VoidCallback onTap,
    required bool mic,
    bool? selected,
  }) => ScreenRow(
    key: ValueKey(('device', mic, device.id, device.name)),
    icon: Icon(
      mic
          ? Icons.mic_none
          : device.description.toLowerCase().contains('head')
          ? Icons.headphones
          : Icons.speaker_outlined,
      size: 20,
    ),
    label: device.description.isEmpty ? device.name : device.description,
    detail: device.available ? null : 'Not plugged in',
    selected: selected ?? device.active,
    enabled: enabled && device.available,
    onTap: onTap,
    trailing: (selected ?? device.active)
        ? const Padding(
            padding: EdgeInsets.only(right: 6),
            child: Icon(Icons.check, size: 20),
          )
        : null,
  );

  List<Widget> output() {
    final s = widget.services;
    final devices = ref.watch(audioDevicesProvider);
    final streams = ref.watch(appAudioProvider);
    final available = ref.watch(s.volumeAvailable);
    final muted = ref.watch(s.muted);
    final volume = available ? ref.watch(s.volume) : null;
    final apps = ref.read(appAudioProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final target = outputIdentity(devices);
    return [
      const PartTitle('Play through'),
      if (devices.error case final error?) ScreenNote(error, error: true),
      for (final device in devices.devices)
        deviceRow(
          device,
          mic: false,
          enabled: !devices.changing,
          onTap: () =>
              ref.read(audioDevicesProvider.notifier).select(device.name),
        ),
      if (devices.devices.isEmpty)
        ScreenNote(devices.loading ? 'Loading…' : 'No outputs found'),
      const PartTitle('Volume'),
      heading(
        'All sound',
        volume,
        muted,
        mute('all sound', muted, available ? () => s.setMuted(!muted) : null),
      ),
      LevelSlider(
        key: const ValueKey('output-volume'),
        interactionKey: target,
        label: 'All sound',
        value: volume,
        icon: muted ? Icons.volume_off : Icons.volume_up,
        muted: muted,
        reason: available ? null : 'No output',
        onStart: () {
          if (!sameAudioTarget(container, target)) return;
          s.beginVolumeInteraction();
          if (muted) s.setMuted(false);
        },
        onChanged: (v) {
          if (sameAudioTarget(container, target)) s.setVolume(v);
        },
        onCommit: (v) {
          if (sameAudioTarget(container, target)) s.commitVolume(v);
        },
      ),
      const PartTitle('Apps'),
      if (streams.error case final error?) ScreenNote(error, error: true),
      if (streams.streams.isEmpty)
        ScreenNote(streams.loading ? 'Loading…' : 'No app is playing sound'),
      for (final stream in streams.streams)
        Column(
          key: ValueKey(('app-audio', stream.id, stream.appId)),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(
              stream.name,
              stream.level,
              stream.muted,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (devices.devices.length > 1)
                    RoundButton(
                      Icons.speaker_group_outlined,
                      'Choose the output of ${stream.name}',
                      () => setState(
                        () => routing = routing == stream.id ? null : stream.id,
                      ),
                      size: 32,
                      iconSize: 18,
                      toggled: routing == stream.id,
                    ),
                  mute(
                    stream.name,
                    stream.muted,
                    () => apps.setMuted(stream.id, !stream.muted),
                  ),
                ],
              ),
            ),
            if (routing == stream.id)
              for (final device in devices.devices)
                deviceRow(
                  device,
                  mic: false,
                  enabled: true,
                  selected: device.id == stream.deviceId,
                  onTap: () {
                    apps.sendTo(stream.id, device);
                    setState(() => routing = null);
                  },
                ),
            LevelSlider(
              key: ValueKey(('stream-volume', stream.id)),
              interactionKey: (stream.id, stream.appId),
              label: stream.name,
              value: stream.level,
              icon: stream.muted ? Icons.volume_off : Icons.volume_up,
              muted: stream.muted,
              onStart: () {
                if (stream.muted) apps.setMuted(stream.id, false);
              },
              onChanged: (v) => apps.setVolume(stream.id, v),
              onCommit: (v) => apps.commitVolume(stream.id, v),
            ),
          ],
        ),
    ];
  }

  List<Widget> recording() {
    final mic = ref.watch(microphonesProvider);
    final control = ref.read(microphonesProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final target = inputIdentity(mic);
    return [
      const PartTitle('Record with'),
      if (mic == null || mic.devices.isEmpty)
        const ScreenNote('No inputs found'),
      for (final device in mic?.devices ?? const <AudioOutputDevice>[])
        deviceRow(
          device,
          mic: true,
          enabled: true,
          onTap: () => control.select(device),
        ),
      const PartTitle('Volume'),
      heading(
        'Microphone',
        mic?.level,
        mic?.muted ?? false,
        mute(
          'microphone',
          mic?.muted ?? false,
          mic == null ? null : () => control.setMuted(!mic.muted),
          mic: true,
        ),
      ),
      LevelSlider(
        key: const ValueKey('input-volume'),
        interactionKey: target,
        label: 'Microphone',
        value: mic?.level,
        icon: mic?.muted ?? true ? Icons.mic_off : Icons.mic,
        muted: mic?.muted ?? false,
        reason: mic == null ? 'No input' : null,
        onStart: () {
          if (!sameAudioTarget(container, target, input: true)) return;
          if (mic?.muted ?? false) control.setMuted(false);
        },
        onChanged: (v) {
          if (sameAudioTarget(container, target, input: true)) {
            control.setLevel(v);
          }
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ScreenFrame(
    title: 'Sound',
    actions: [
      PillButton('Sound settings', widget.onSettings),
      PillButton('Done', widget.onDone, kind: PillKind.filled),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedTabs(
          labels: const ['Output', 'Input'],
          selected: input ? 1 : 0,
          onSelected: (i) => setState(() => input = i == 1),
        ),
        ...input ? recording() : output(),
      ],
    ),
  );
}
