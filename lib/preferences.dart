// SPDX-License-Identifier: GPL-3.0-only
/// Sidebar preferences. Every change applies and is saved at once.
library;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_picker.dart';
import 'controls.dart';
import 'dashboard_hover.dart';
import 'level_slider.dart';
import 'look.dart';
import 'options.dart';
import 'shortcut_offer.dart';
import 'smooth.dart';

class PreferencesScreen extends ConsumerStatefulWidget {
  const PreferencesScreen({
    super.key,
    required this.onBanner,
    required this.onCapture,
    required this.onDone,
    this.atLyrics = false,
  });
  final VoidCallback onBanner;
  final VoidCallback onCapture;
  final VoidCallback onDone;

  /// Opens with Online lyrics in sight.
  final bool atLyrics;
  @override
  ConsumerState<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends ConsumerState<PreferencesScreen> {
  bool resetting = false;
  final lyrics = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (!widget.atLyrics) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = lyrics.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 1);
    });
  }

  Widget section(String title) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget level(
    IconData icon,
    String label,
    String shown,
    double value,
    double max,
    ValueChanged<double>? onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          Text(
            shown,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      LevelSlider(
        label: label,
        value: value.clamp(0, max) / max,
        icon: icon,
        max: max.round(),
        onChanged: onChanged == null
            ? null
            : (v) => onChanged((v * max).roundToDouble()),
        reason: onChanged == null ? shown : null,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    if (resetting) {
      return ScreenFrame(
        key: const ValueKey('reset'),
        title: 'Reset sidebar preferences?',
        actions: [
          PillButton(
            'Cancel',
            () => setState(() => resetting = false),
            autofocus: true,
          ),
          PillButton('Reset', () {
            resetPreferences(ref);
            setState(() => resetting = false);
          }, kind: PillKind.danger),
        ],
        child: Text(
          'Look, banner, behavior and online lyrics go back to their defaults. '
          'Your tasks and the Capture settings are kept.',
          style: TextStyle(fontSize: 14, color: look.colors.onSurfaceVariant),
        ),
      );
    }
    final blurOn = ShellTheme.of(context).backdropBlurEnabled;
    final own = ref.watch(shellSettingsProvider.select(ownTransparency));
    final see = own ?? 100 * (1 - ShellTheme.of(context).effectivePanelOpacity);
    final strength = blur.watch(ref);
    final file = banner.watch(ref);
    const gap = SizedBox(height: 4);
    return ScreenFrame(
      title: 'Sidebar preferences',
      actions: [
        PillButton('Reset', () => setState(() => resetting = true)),
        PillButton('Done', widget.onDone, kind: PillKind.filled),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          section('Look'),
          level(
            Icons.opacity,
            'Transparency',
            own == null ? 'System' : '${see.round()}%',
            see,
            transparency.max,
            (v) => transparency.save(ref, v),
          ),
          level(
            Icons.blur_on,
            'Blur',
            blurOn ? '${strength.round()}% of system' : 'Off in Denial',
            strength,
            blur.max,
            blurOn ? (v) => blur.save(ref, v) : null,
          ),
          if (!blurOn)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Blur is off in Denial Settings, so only transparency applies.',
                style: TextStyle(
                  fontSize: 12,
                  color: look.colors.onSurfaceVariant,
                ),
              ),
            ),
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: SmoothBox(
              color: look.block,
              borderRadius: look.radius(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.image_outlined, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: RowText(
                    'Banner',
                    file.isEmpty ? 'Current wallpaper' : fileName(file),
                  ),
                ),
                const SizedBox(width: 8),
                PillButton('Change', widget.onBanner),
              ],
            ),
          ),
          section('Behavior'),
          SwitchRow(
            icon: Icons.border_left,
            label: 'Open from the left edge',
            detail: 'Rest the mouse on it or swipe in from it',
            color: look.block,
            value: edgeOpens.watch(ref),
            onChanged: (v) => edgeOpens.save(ref, v),
          ),
          gap,
          SwitchRow(
            icon: Icons.fullscreen,
            label: 'Hide in fullscreen',
            detail: 'When any app is fullscreen, on any monitor',
            color: look.block,
            value: hideFullscreen.watch(ref),
            onChanged: (v) => hideFullscreen.save(ref, v),
          ),
          gap,
          _Block(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const DashboardHoverControl(),
                const SizedBox(height: 8),
                const ShortcutOffer(),
              ],
            ),
          ),
          section('Capture'),
          ScreenRow(
            icon: const Icon(Icons.photo_camera_outlined, size: 20),
            label: 'Capture',
            detail: 'Folder, default area and notification',
            onTap: widget.onCapture,
          ),
          section('Lyrics'),
          SwitchRow(
            key: lyrics,
            icon: Icons.lyrics_outlined,
            label: 'Online lyrics (Spotify only)',
            detail: 'Sends title, artist, album and length to LRCLIB. May search by title and artist for word timing.',
            color: look.block,
            value: onlineLyrics.watch(ref),
            onChanged: (v) => onlineLyrics.save(ref, v),
          ),
        ],
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: SmoothBox(color: look.block, borderRadius: look.radius(14)),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 13),
        child: child,
      ),
    );
  }
}

/// Says whether Denial's dashboard still opens from its edge, and undoes what
/// this plugin did to it.
class DashboardHoverControl extends ConsumerWidget {
  const DashboardHoverControl({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(shellSettingsProvider);
    final ready =
        ref.watch(shellSettingsSyncStatusProvider).phase ==
        ShellSettingsSyncPhase.ready;
    final on = dashboardHoverEnabled(settings);
    final restorable =
        !on &&
        dashboardHoverClaimed(settings) &&
        dashboardHoverWasEnabled(settings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          on
              ? 'The Denial dashboard also opens when the mouse touches its '
                    'edge.'
              : restorable
              ? 'The sidebar turned off the Denial dashboard edge. '
                    'Restore it before you remove this plugin.'
              : 'The Denial dashboard edge is off.',
        ),
        if (on || restorable) ...[
          const SizedBox(height: 6),
          PillButton(
            on ? 'Turn off dashboard edge' : 'Restore dashboard edge',
            !ready
                ? null
                : () => (on ? turnOffDashboardHover : restoreDashboardHover)(
                    ref.read(shellSettingsProvider),
                    ref.read(shellSettingsProvider.notifier),
                  ),
          ),
        ],
      ],
    );
  }
}
