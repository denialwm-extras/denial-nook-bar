// SPDX-License-Identifier: GPL-3.0-only
/// An offer to add one shortcut. Nothing is looked up or saved until the user
/// presses a button, and a shortcut in use is never replaced.
library;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';

const sidebarToggleAction = 'licorice_nook_bar.toggle';
const shortcutCandidates = ['Super+S', 'Super+D', 'Super+B', 'Super+Shift+B'];

DenialShortcutBinding _binding(String shortcut) => DenialShortcutBinding(
  shortcut: shortcut,
  target: const DenialShortcutPluginActionTarget(sidebarToggleAction),
);

class ShortcutOffer extends ConsumerStatefulWidget {
  const ShortcutOffer({super.key});
  @override
  ConsumerState<ShortcutOffer> createState() => _ShortcutOfferState();
}

class _ShortcutOfferState extends ConsumerState<ShortcutOffer> {
  String? offered;
  String? notice;
  bool working = false;

  Future<void> perform(Future<void> Function() action) async {
    setState(() {
      working = true;
      notice = null;
    });
    try {
      await action();
    } catch (_) {
      notice = 'Shortcuts are unavailable. Use Denial Settings.';
    }
    if (mounted) setState(() => working = false);
  }

  Future<bool> free(String shortcut) async =>
      (await ref
              .read(shortcutConfigurationProvider.notifier)
              .validateShortcut(shortcut: _binding(shortcut)))
          .isValid;

  Future<void> find() => perform(() async {
    for (final candidate in shortcutCandidates) {
      final available = await free(candidate);
      if (!mounted) return;
      if (available) {
        offered = candidate;
        return;
      }
    }
    notice = 'The suggested shortcuts are in use. Choose one in Settings.';
  });

  Future<void> add(String shortcut) => perform(() async {
    offered = null;
    // Taken meanwhile: Denial would refuse it too, but this says why.
    if (!await free(shortcut)) {
      notice = '$shortcut is now in use. Nothing was changed.';
      return;
    }
    if (!mounted) return;
    final added = await ref
        .read(shortcutConfigurationProvider.notifier)
        .addShortcut(_binding(shortcut));
    if (!added) notice = 'The shortcut was not saved. Nothing was changed.';
  });

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shortcutConfigurationProvider);
    final configuration = state.configuration;
    final current = [
      for (final binding in configuration?.shortcuts ?? const [])
        if (binding.target case DenialShortcutPluginActionTarget(:final id)
            when id == sidebarToggleAction)
          binding.shortcut,
    ];
    final listed =
        configuration?.pluginActions.any((a) => a.id == sidebarToggleAction) ??
        false;
    final enabled = listed && !working && !state.busy;
    final candidate = offered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          current.isNotEmpty
              ? 'Shortcut: ${current.join(', ')}'
              : candidate != null
              ? '$candidate is free. Add it to open and close the sidebar?'
              : listed
              ? 'No shortcut opens the sidebar.'
              : 'Shortcuts are not available yet.',
        ),
        if (notice != null) Text(notice!),
        if (current.isEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (candidate == null)
                PillButton(
                  'Suggest a free shortcut',
                  enabled ? find : null,
                  kind: PillKind.filled,
                  height: 40,
                )
              else ...[
                PillButton(
                  'Add $candidate',
                  enabled ? () => add(candidate) : null,
                  kind: PillKind.filled,
                  height: 40,
                ),
                PillButton(
                  'Not now',
                  working ? null : () => setState(() => offered = null),
                  height: 40,
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
