// SPDX-License-Identifier: GPL-3.0-only
/// The Recording tab of the Capture page.
library;

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_control.dart';
import 'capture_controller.dart';
import 'capture_files.dart';
import 'capture_parts.dart';
import 'capture_screen.dart';
import 'controls.dart';
import 'look.dart';
import 'options.dart';
import 'recording_controller.dart';

const _locked = 'Can be changed after this recording';

/// A list that is open below its row.
enum _List { display, system, microphone }

class RecordingTab extends ConsumerStatefulWidget {
  const RecordingTab({super.key});
  @override
  ConsumerState<RecordingTab> createState() => _RecordingTabState();
}

class _RecordingTabState extends ConsumerState<RecordingTab> {
  _List? open;

  void toggle(_List list) {
    if (list != _List.display && open != list) {
      // Something may have been plugged in.
      ref.invalidate(audioSourcesProvider);
    }
    setState(() => open = open == list ? null : list);
  }

  /// Opens the list that may solve [problem].
  void solve(CaptureProblem problem) {
    if (problem != CaptureProblem.display) ref.invalidate(audioSourcesProvider);
    final settings = ref.read(shellSettingsProvider);
    setState(
      () => open = switch (problem) {
        CaptureProblem.display => _List.display,
        CaptureProblem.microphoneLost => _List.microphone,
        CaptureProblem.systemLost => _List.system,
        // The one that is not there, of those that are on.
        _ =>
          recordSystem.read(settings) &&
                  (!recordMicrophone.read(settings) || !here(system: false))
              ? _List.system
              : _List.microphone,
      },
    );
  }

  bool here({required bool system}) =>
      chosenSource(
        ref.read(shellSettingsProvider),
        ref.read(audioSourcesProvider).value ?? const [],
        system: system,
        outputs: ref.read(audioDevicesProvider),
        inputs: ref.read(microphonesProvider),
      ) !=
      null;

  Widget choice(
    IconData icon,
    String label,
    String? detail, {
    required bool selected,
    required VoidCallback onTap,
  }) => ScreenRow(
    icon: Icon(icon, size: 20),
    label: label,
    detail: detail,
    selected: selected,
    onTap: () {
      onTap();
      setState(() => open = null);
    },
    trailing: selected
        ? const Padding(
            padding: EdgeInsets.only(right: 6),
            child: Icon(Icons.check, size: 20),
          )
        : null,
  );

  /// A row that opens [list] below it.
  Widget opener(
    _List list,
    String label,
    String value, {
    required bool busy,
    bool wrong = false,
    bool quiet = false,
  }) {
    final look = SidebarLook.of(context);
    final shown = open == list;
    return Pressable(
      label: '$label, $value',
      tooltip: busy ? _locked : null,
      toggled: shown,
      onTap: busy ? null : () => toggle(list),
      radius: 14,
      color: look.block,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: quiet ? 40 : 52),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: quiet ? 4 : 8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!quiet) Text(label, style: strongText),
                    // In the button, to know when it is lit or off.
                    Builder(
                      builder: (context) => EllipsisText(
                        quiet ? '$label: $value' : value,
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 12,
                          color: wrong
                              ? look.colors.error
                              : quietColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(shown ? Icons.expand_less : Icons.expand_more, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> display({required bool busy}) {
    final outputs = recordableOutputs(ref.watch(displayLayoutProvider));
    final chosen = recordingDisplay.watch(ref);
    final there = chosen.isEmpty || outputs.any((o) => o.name == chosen);
    return [
      opener(
        _List.display,
        'Display',
        chosen.isEmpty
            ? 'Sidebar display'
            : there
            ? chosen
            : '$chosen is not connected',
        wrong: !there,
        busy: busy,
      ),
      if (open == _List.display && !busy)
        _Options([
          choice(
            Icons.view_sidebar_outlined,
            'Sidebar display',
            'The one the sidebar is on',
            selected: chosen.isEmpty,
            onTap: () => recordingDisplay.save(ref, ''),
          ),
          for (final o in outputs)
            choice(
              Icons.monitor,
              o.name,
              '${o.pixelSize.width.round()} × ${o.pixelSize.height.round()}',
              selected: o.name == chosen,
              onTap: () => recordingDisplay.save(ref, o.name),
            ),
        ]),
    ];
  }

  List<Widget> audio({
    required String label,
    required SwitchOption on,
    required TextOption source,
    required bool system,
    required bool busy,
  }) {
    final list = system ? _List.system : _List.microphone;
    final standard = system ? 'Default output' : 'Default input';
    final enabled = on.watch(ref);
    final chosen = source.watch(ref);
    final sources = ref.watch(audioSourcesProvider);
    final all = [...?sources.value?.where((s) => s.system == system)];
    final current = chosenSource(
      ref.watch(shellSettingsProvider),
      all,
      system: system,
      outputs: ref.watch(audioDevicesProvider),
      inputs: ref.watch(microphonesProvider),
    );
    final known = !sources.isLoading;
    return [
      SwitchRow(
        label: label,
        color: SidebarLook.of(context).block,
        value: enabled,
        onChanged: busy ? null : (v) => on.save(ref, v),
      ),
      opener(
        list,
        'Source',
        current == null && known
            ? 'Audio source unavailable'
            : chosen.isEmpty
            ? current == null
                  ? standard
                  : '$standard (${current.name})'
            : current?.name ?? 'Loading…',
        wrong: enabled && current == null && known,
        busy: busy,
        quiet: true,
      ),
      if (open == list && !busy)
        _Options([
          // Choosing a source does not turn its sound on.
          if (!enabled) ScreenNote('Turn on $label to record this.'),
          choice(
            system ? Icons.speaker_outlined : Icons.mic_none,
            standard,
            'The one in use when the recording starts',
            selected: chosen.isEmpty,
            onTap: () => source.save(ref, ''),
          ),
          for (final s in all)
            choice(
              system ? Icons.speaker_outlined : Icons.mic_none,
              s.name,
              null,
              selected: s.id == chosen,
              onTap: () => source.save(ref, s.id),
            ),
          if (known && sources.value == null)
            const ScreenNote(
              'The audio sources could not be read.',
              error: true,
            )
          else if (known && all.isEmpty)
            const ScreenNote('No source found'),
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final programs = ref.watch(captureProgramsProvider).value;
    final problem = ref.watch(
      captureProvider.select(
        (s) => s.about == CaptureMode.record ? s.problem : null,
      ),
    );
    final missing = recordingUnavailable(programs, CaptureArea.full);
    if (missing != null) {
      return CaptureCard(child: RowText(noRecording, '$missing.'));
    }
    final region = recordingUnavailable(programs, CaptureArea.region);
    final busy = ref.watch(recordingProvider.select((s) => s.busy));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        if (recordingControlPlace.watch(ref).isNotEmpty)
          PillButton(
            'Reset recording control',
            () => recordingControlPlace.save(ref, ''),
            height: 40,
          ),
        if (region != null) ScreenNote('$region.', error: true),
        if (busy)
          const ScreenNote(
            'A recording is in progress. Only the folder can be changed, for '
            'the next one.',
          ),
        if (problem != null)
          ProblemCard(
            CaptureMode.record,
            onChoose: busy ? null : () => solve(problem),
          ),
        const FolderCard(CaptureMode.record, 'Save recordings to'),
        ...display(busy: busy),
        const CaptureCard(
          child: RowText('File format', 'System default (MP4)'),
        ),
        const PartTitle('Audio sources'),
        ...audio(
          label: 'System audio',
          on: recordSystem,
          source: recordSystemSource,
          system: true,
          busy: busy,
        ),
        ...audio(
          label: 'Microphone / headset',
          on: recordMicrophone,
          source: recordMicrophoneSource,
          system: false,
          busy: busy,
        ),
        const PartTitle('Picture'),
        AreaCard(
          CaptureMode.record,
          'Capture area',
          locked: busy ? _locked : null,
        ),
        SwitchRow(
          label: 'Show pointer',
          color: SidebarLook.of(context).block,
          value: recordPointer.watch(ref),
          onChanged: busy ? null : (v) => recordPointer.save(ref, v),
        ),
      ],
    );
  }
}

/// The open list, moved in a little so that it belongs to the row above.
class _Options extends StatelessWidget {
  const _Options(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
