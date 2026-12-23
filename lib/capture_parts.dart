// SPDX-License-Identifier: GPL-3.0-only
/// What both tabs of the Capture page are made of.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/applications.dart' show runtimePathsProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_controller.dart';
import 'controls.dart';
import 'look.dart';
import 'smooth.dart';

const strongText = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);

String elapsedText(Duration time) {
  String two(int n) => '$n'.padLeft(2, '0');
  final rest = '${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  return time.inHours > 0 ? '${time.inHours}:$rest' : rest;
}

/// The time since [since]. It wakes once a second, when the text changes.
class Elapsed extends ConsumerStatefulWidget {
  const Elapsed(this.since, {super.key, required this.style});
  final DateTime since;
  final TextStyle style;
  @override
  ConsumerState<Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends ConsumerState<Elapsed> {
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final past = ref.watch(captureClockProvider)().difference(widget.since);
    // The clock may have been set back.
    final time = past.isNegative ? Duration.zero : past;
    timer?.cancel();
    timer = Timer(
      Duration(milliseconds: 1000 - time.inMilliseconds % 1000),
      () => setState(() {}),
    );
    return Text(
      elapsedText(time),
      maxLines: 1,
      style: widget.style.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class CaptureCard extends StatelessWidget {
  const CaptureCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: SmoothBox(color: look.block, borderRadius: look.radius(14)),
      child: child,
    );
  }
}

/// What went wrong with the last capture of [mode]. [onChoose] is for a
/// problem that another choice on the page may solve.
class ProblemCard extends ConsumerWidget {
  const ProblemCard(this.mode, {super.key, this.onChoose});
  final CaptureMode mode;
  final VoidCallback? onChoose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(captureProvider);
    final control = ref.read(captureProvider.notifier);
    final problem = state.problem;
    if (problem == null || state.about != mode) return const SizedBox();
    final action = problem.action;
    return CaptureCard(
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 20,
                  color: SidebarLook.of(context).colors.error,
                ),
                Expanded(
                  child: RowText(problem.title, state.detail ?? problem.detail),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (problem.aboutFolder)
                  PillButton(
                    'Choose folder',
                    state.picking ? null : () => control.chooseFolder(mode),
                    kind: PillKind.filled,
                    height: 40,
                  )
                else if (action != null && !problem.retry && onChoose != null)
                  PillButton(
                    action,
                    onChoose,
                    kind: PillKind.filled,
                    height: 40,
                  ),
                PillButton('Dismiss', control.forgetProblem, height: 40),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Where captures of [mode] go, and the way to another folder.
class FolderCard extends ConsumerWidget {
  const FolderCard(this.mode, this.label, {super.key});
  final CaptureMode mode;
  final String label;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SidebarLook.of(context);
    final state = ref.watch(captureProvider);
    final control = ref.read(captureProvider.notifier);
    final folder = ref.watch(captureFolderProvider(mode)).value ?? '';
    final home = ref.watch(runtimePathsProvider).homeDir;
    final shown = folder.startsWith('$home/')
        ? '~${folder.substring(home.length)}'
        : folder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Pressable(
          label: '$label, $folder. Choose folder',
          onTap: state.busy || state.picking
              ? null
              : () => control.chooseFolder(mode),
          radius: 14,
          color: look.block,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: strongText),
                        // In the button, to know when it is lit.
                        Builder(
                          builder: (context) => EllipsisText(
                            shown,
                            maxLines: 2,
                            tooltip: folder,
                            style: TextStyle(
                              fontSize: 12,
                              color: quietColor(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right, size: 20),
                ],
              ),
            ),
          ),
        ),
        if (state.about == mode && state.picking)
          DialogCard(control.cancelPicker),
        if (state.about == mode && state.portalFailed) _PathEntry(mode, folder),
      ],
    );
  }
}

/// In the panel while the system's folder dialog is open.
class DialogCard extends StatelessWidget {
  const DialogCard(this.onCancel, {super.key});
  final VoidCallback onCancel;
  @override
  Widget build(BuildContext context) => CaptureCard(
    child: Row(
      spacing: 8,
      children: [
        const Expanded(
          child: Text(
            'Choose a folder in the system dialog.',
            style: strongText,
          ),
        ),
        PillButton('Cancel', onCancel, height: 40),
      ],
    ),
  );
}

/// Only for when the system's own dialog does not work.
class _PathEntry extends ConsumerStatefulWidget {
  const _PathEntry(this.mode, this.folder);
  final CaptureMode mode;
  final String folder;
  @override
  ConsumerState<_PathEntry> createState() => _PathEntryState();
}

class _PathEntryState extends ConsumerState<_PathEntry> {
  final path = TextEditingController();
  bool typing = false;

  @override
  void dispose() {
    path.dispose();
    super.dispose();
  }

  void save() =>
      ref.read(captureProvider.notifier).saveFolder(path.text, widget.mode);

  @override
  Widget build(BuildContext context) => CaptureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(
          liveRegion: true,
          child: const Text('Could not open folder picker', style: strongText),
        ),
        if (typing)
          LineInput(
            label: 'Folder path',
            controller: path,
            autofocus: true,
            maxLength: 4096,
            onSubmitted: (_) => save(),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PillButton(
              'Retry',
              () =>
                  ref.read(captureProvider.notifier).chooseFolder(widget.mode),
              height: 40,
            ),
            typing
                ? PillButton('Save', save, kind: PillKind.filled, height: 40)
                : PillButton('Enter path', () {
                    path.text = widget.folder;
                    setState(() => typing = true);
                  }, height: 40),
          ],
        ),
      ],
    ),
  );
}
