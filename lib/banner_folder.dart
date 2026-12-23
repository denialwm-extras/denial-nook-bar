// SPDX-License-Identifier: GPL-3.0-only
/// The folder that each tab of the banner picker starts at, and the system's
/// folder dialog that chooses it.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/applications.dart' show runtimePathsProvider;
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_media.dart';
import 'capture_controller.dart' show folderPickerProvider;
import 'capture_parts.dart' show CaptureCard, DialogCard, strongText;
import 'controls.dart';
import 'options.dart';
import 'state.dart';

/// Where the picker is: the folders opened below the one of the tab, each with
/// how far the list before it was scrolled, and the file chosen so far.
typedef BannerPlace = ({
  int tab,
  List<({String folder, double before})> way,
  double scrolled,
  BannerChoice draft,
});

enum DialogStep { none, open, failed }

/// The dialog of [tab], and how many folders were chosen since the start.
typedef BannerDialog = ({int tab, DialogStep step, int chosen});

final bannerDialogProvider =
    NotifierProvider<BannerDialogControl, BannerDialog>(
      BannerDialogControl.new,
    );

class BannerDialogControl extends Notifier<BannerDialog> {
  @override
  BannerDialog build() => (tab: 0, step: DialogStep.none, chosen: 0);

  /// Where the picker was when the panel left for the dialog.
  BannerPlace? kept;

  /// The picker is gone. It comes back to [place] only from the dialog.
  void left(BannerPlace place) {
    if (!ref.mounted) return;
    kept = state.step == DialogStep.open ? place : null;
    if (state.step != DialogStep.failed) return;
    // Not while the widgets are being taken down.
    scheduleMicrotask(() {
      if (ref.mounted && state.step == DialogStep.failed) {
        state = (tab: state.tab, step: DialogStep.none, chosen: state.chosen);
      }
    });
  }

  /// Opens the system's folder dialog at [current]. The panel makes room for
  /// it, and comes back to the picker with the answer.
  Future<void> choose(int tab, String current) async {
    if (state.step == DialogStep.open) return;
    final monitor = sidebar.monitor;
    var closed = false, failed = false;
    String? folder;
    state = (tab: tab, step: DialogStep.open, chosen: state.chosen);
    try {
      folder = await ref
          .read(folderPickerProvider)
          .pick(
            current: current,
            onAsked: () {
              closed = true;
              sidebar.close();
            },
          );
    } on Object {
      failed = true;
    }
    if (!ref.mounted) return;
    if (folder != null) {
      while (folder!.length > 1 && folder.endsWith('/')) {
        folder = folder.substring(0, folder.length - 1);
      }
      ref
          .read(shellSettingsProvider.notifier)
          .setPluginOption(bannerFolders[tab].id, folder);
      if (kept case final place?) {
        kept = (tab: tab, way: [], scrolled: 0, draft: place.draft);
      }
    }
    state = (
      tab: tab,
      step: failed ? DialogStep.failed : DialogStep.none,
      chosen: state.chosen + (folder == null ? 0 : 1),
    );
    if (closed) sidebar.openBanner(monitor);
  }

  void cancel() => ref.read(folderPickerProvider).cancel();
}

/// Names the folder of a tab, with a button for another one.
class BannerFolderCard extends ConsumerWidget {
  const BannerFolderCard({
    super.key,
    required this.folder,
    required this.onChoose,
    required this.onDefault,
  });
  final String folder;
  final VoidCallback onChoose;

  /// Null when the folder is the default.
  final VoidCallback? onDefault;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(
      bannerDialogProvider.select((s) => s.step == DialogStep.open),
    );
    if (open) {
      return DialogCard(ref.read(bannerDialogProvider.notifier).cancel);
    }
    final home = ref.watch(runtimePathsProvider).homeDir;
    return CaptureCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Folder', style: strongText),
                EllipsisText(
                  folder.startsWith('$home/')
                      ? '~${folder.substring(home.length)}'
                      : folder,
                  maxLines: 2,
                  tooltip: folder,
                  style: TextStyle(fontSize: 12, color: quietColor(context)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onDefault != null) ...[
            RoundButton(Icons.restart_alt, 'Use default folder', onDefault),
            const SizedBox(width: 4),
          ],
          PillButton('Choose folder', onChoose, icon: Icons.folder_open),
        ],
      ),
    );
  }
}
