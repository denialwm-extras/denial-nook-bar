// SPDX-License-Identifier: GPL-3.0-only
/// The Capture page. Every change is saved at once.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_control.dart';
import 'capture_controller.dart';
import 'capture_files.dart';
import 'capture_parts.dart';
import 'controls.dart';
import 'look.dart';
import 'options.dart';
import 'recording_tab.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  late CaptureMode tab;

  @override
  void initState() {
    super.initState();
    final state = ref.read(captureProvider);
    // What there is something to say about comes first.
    tab = state.problem != null || state.portalFailed || state.picking
        ? state.about
        : state.mode;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<(CaptureProblem?, CaptureMode)>(
      captureProvider.select((s) => (s.problem, s.about)),
      (_, now) {
        if (now.$1 != null && now.$2 != tab) setState(() => tab = now.$2);
      },
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              RoundButton(Icons.arrow_back, 'Back', widget.onDone, size: 40),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text(
                    'Capture',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        CaptureChoices(
          labels: const ['Screenshot', 'Recording'],
          selected: tab.index,
          check: false,
          onSelected: (i) => setState(() => tab = CaptureMode.values[i]),
        ),
        const SizedBox(height: 12),
        Flexible(
          child: SingleChildScrollView(
            key: ValueKey(tab),
            child: tab == CaptureMode.record
                ? const RecordingTab()
                : const _ScreenshotTab(),
          ),
        ),
      ],
    );
  }
}

class _ScreenshotTab extends ConsumerWidget {
  const _ScreenshotTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(captureProgramsProvider).value;
    final missing =
        screenshotUnavailable(programs, CaptureArea.full) ??
        screenshotUnavailable(programs, CaptureArea.region);
    final problem = ref.watch(
      captureProvider.select(
        (s) => s.problem != null && s.about == CaptureMode.screenshot,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        if (missing != null) ScreenNote('$missing.', error: true),
        if (problem) const ProblemCard(CaptureMode.screenshot),
        const FolderCard(CaptureMode.screenshot, 'Save screenshots to'),
        const AreaCard(CaptureMode.screenshot, 'Default area'),
        const CaptureCard(child: RowText('File format', 'PNG')),
        const PartTitle('After capture'),
        SwitchRow(
          label: 'Show saved notification',
          color: SidebarLook.of(context).block,
          value: screenshotNotice.watch(ref),
          onChanged: (v) => screenshotNotice.save(ref, v),
        ),
      ],
    );
  }
}

/// The area that is captured unless another one is chosen in the menu.
class AreaCard extends ConsumerWidget {
  const AreaCard(this.mode, this.label, {super.key, this.locked});
  final CaptureMode mode;
  final String label;

  /// Why it cannot be changed now.
  final String? locked;
  @override
  Widget build(BuildContext context, WidgetRef ref) => CaptureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(label, style: strongText),
        CaptureChoices(
          labels: [for (final a in CaptureArea.values) a.label],
          selected: ref
              .watch<CaptureArea>(captureDefaultAreaProvider(mode))
              .index,
          unavailable: {
            if (locked case final locked?)
              for (final a in CaptureArea.values) a.index: locked,
          },
          onSelected: (i) => ref
              .read(captureProvider.notifier)
              .chooseDefault(mode, CaptureArea.values[i]),
        ),
      ],
    ),
  );
}
