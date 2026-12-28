// SPDX-License-Identifier: GPL-3.0-only
@Plugin()
library;

import 'dart:async';

import 'package:denial_sdk/composition.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'controls.dart';
import 'dashboard_hover.dart';
import 'edge_strip.dart';
import 'old_names.dart';
import 'options.dart';
import 'panel.dart';
import 'panel_area.dart';
import 'player_choice.dart';
import 'recording_frame.dart';
import 'recording_controller.dart';
import 'slide.dart';
import 'state.dart';

export 'options.dart';
export 'panel.dart' show SidebarPanel, SidebarScreen, sidebarTheme;
export 'state.dart';

@Provides(ShellSettingsPage)
class SidebarSettings implements ShellSettingsPage {
  const SidebarSettings();
  @override
  String get id => 'licorice_nook_bar.settings';
  @override
  String title(BuildContext context) => 'Nook Bar for Denial';
  @override
  List<SettingsRow> rows(BuildContext context) => [
    SettingsRow(
      edgeOpens,
      label: 'Open from the left edge',
      description:
          'Rest the mouse on the left edge or swipe in from it. The dashboard '
          'hover control is in the sidebar, under Sidebar preferences.',
    ),
    SettingsRow(
      hideFullscreen,
      label: 'Hide in fullscreen',
      description: 'When any app is fullscreen, on any monitor.',
    ),
    SettingsRow(
      onlineLyrics,
      label: 'Online lyrics',
      description:
          'Allow title, artist, album and duration to be sent to LRCLIB.',
    ),
    SettingsRow(
      transparency,
      label: 'Transparency',
      description:
          'Until you move it, the sidebar follows the transparency of Denial. '
          'Reset in Sidebar preferences goes back to that.',
    ),
    SettingsRow(
      blur,
      label: 'Blur',
      description: 'A share of the blur that Denial uses everywhere.',
    ),
    SettingsRow(
      profileName,
      label: 'Your name',
      description: 'Empty uses the name in your Denial profile.',
    ),
    SettingsRow(avatar, label: 'Avatar file'),
    SettingsRow(banner, label: 'Banner file'),
  ];
}

@Provides(ShellAction)
class ToggleSidebar implements ShellAction {
  const ToggleSidebar();
  @override
  String get id => 'licorice_nook_bar.toggle';
  @override
  String get provider => 'Nook Bar for Denial';
  @override
  String label(BuildContext context) => 'Toggle sidebar';
  @override
  String description(BuildContext context) =>
      'Open or close the sidebar on this monitor.';
  @override
  void invoke(ShellActionContext context) => sidebar.toggle(context.monitorId);
}

@Provides(ShellAction)
class OpenSidebar extends ToggleSidebar {
  const OpenSidebar();
  @override
  String get id => 'licorice_nook_bar.open';
  @override
  String label(BuildContext context) => 'Open sidebar';
  @override
  void invoke(ShellActionContext context) => sidebar.open(context.monitorId);
}

@Provides(ShellAction)
class CloseSidebar extends ToggleSidebar {
  const CloseSidebar();
  @override
  String get id => 'licorice_nook_bar.close';
  @override
  String label(BuildContext context) => 'Close sidebar';
  @override
  void invoke(ShellActionContext context) => sidebar.close();
}

/// Nothing on an output that shows no windows.
ShellSurfacePlacement? _place(ShellSurfaceEnvironment e, Rect bounds) =>
    e.output.inputOnly || e.workArea.intersect(e.output.logicalRect).isEmpty
    ? null
    : ShellSurfacePlacement(bounds: bounds, visible: !e.locked);

/// What is around a surface now, for the views of this plugin.
mixin _Surroundings<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  ShellSurfaceContext get surface;
  late ShellSurfaceEnvironment environment = surface.environment;
  late final StreamSubscription<ShellSurfaceEnvironment> _changes;

  @override
  void initState() {
    super.initState();
    _changes = surface.events.listen((e) {
      if (mounted) setState(() => environment = e);
    });
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }
}

/// Whether an app is fullscreen, on any monitor.
final _anyFullscreen = userAppWindowsProvider.select(
  (windows) => windows.any((w) => w.fullscreen),
);

@Provides(ShellSurface)
class SidebarSurface implements ShellSurface {
  const SidebarSurface();
  @override
  String get id => 'licorice_nook_bar.surface';
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment e) =>
      _place(e, surfaceBounds(e, panelWidth + 2 * panelMargin));

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      SidebarView(surface: surface);
}

class SidebarView extends ConsumerStatefulWidget {
  const SidebarView({super.key, required this.surface});
  final ShellSurfaceContext surface;
  @override
  ConsumerState<SidebarView> createState() => _SidebarViewState();
}

class _SidebarViewState extends ConsumerState<SidebarView> with _Surroundings {
  @override
  ShellSurfaceContext get surface => widget.surface;

  /// Where the panel was last open. It leaves from there.
  Rect? place;
  @override
  void initState() {
    super.initState();
    // Also while closed, or a player that left and came back looks the same.
    final choice = ref.read(playerChoiceProvider);
    ref.listenManual(widget.surface.services.mediaPlayers, (_, next) {
      final players = next.value;
      if (players != null) choice.observe(players);
    }, fireImmediately: true);
  }

  /// The panel of this open turn. The same one again, so that a change of the
  /// surroundings does not build the whole panel.
  SidebarPanel? panel;
  Widget panelFor(SlideFade fade) {
    final monitor = environment.output.monitorId;
    final last = panel;
    if (last != null && last.fade == fade && last.monitorId == monitor) {
      return last;
    }
    return panel = SidebarPanel(
      services: surface.services,
      monitorId: monitor,
      fade: fade,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fullscreen = ref.watch(_anyFullscreen);
    final hide = hideFullscreen.watch(ref);
    final layout = ref.watch(displayLayoutProvider);
    return ListenableBuilder(
      listenable: sidebar,
      builder: (context, _) {
        final requestedExists =
            layout?.outputs.any(
              (o) => !o.inputOnly && o.monitorId == sidebar.monitor,
            ) ??
            false;
        final target = requestedExists
            ? sidebar.monitor
            : layout?.mainOutput?.monitorId;
        final selected =
            !environment.output.inputOnly &&
            (layout == null
                ? environment.isMainOutput
                : target == environment.output.monitorId);
        final open =
            selected &&
            sidebarVisible(
              opened: sidebar.opened,
              locked: environment.locked,
              hide: hide,
              fullscreen: fullscreen,
            );
        final insets = panelInsets(environment, layout);
        if (open || place == null) place = panelRect(environment, insets);
        final rect = place!;
        // Nothing is drawn over a bar on the left while the panel moves.
        return Padding(
          padding: EdgeInsets.only(left: insets.left),
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: rect.translate(-insets.left, 0),
                  child: _region(
                    open,
                    SidebarSlide(
                      open: open,
                      instant: environment.locked,
                      forCapture: sidebar.forCapture,
                      distance: rect.width + 2 * panelMargin,
                      builder: panelFor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The input stays at the panel's final place while the panel moves, and
  /// goes back to the windows as soon as it starts to leave.
  Widget _region(bool open, Widget child) {
    final keyboard = sidebar.typing
        ? ShellKeyboardPolicy.capture
        : ShellKeyboardPolicy.none;
    return ShellOutsidePressScope(
      debugLabel: 'Sidebar',
      active: open,
      onOutsidePress: sidebar.close,
      keyboardPolicy: keyboard,
      child: ShellInputRegion(
        debugLabel: 'Sidebar',
        active: open,
        child: Listener(
          behavior: open
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onPointerDown: (_) {
            keyboardNavigation.value = false;
            sidebar.takeKeyboard();
          },
          child: child,
        ),
      ),
    );
  }
}

@Provides(ShellSurface)
class SidebarEdgeSurface implements ShellSurface {
  const SidebarEdgeSurface();
  @override
  String get id => 'licorice_nook_bar.edge';
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment e) =>
      _place(e, surfaceBounds(e, edgeStripWidth));

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      SidebarEdgeView(surface: surface);
}

class SidebarEdgeView extends ConsumerStatefulWidget {
  const SidebarEdgeView({super.key, required this.surface});
  final ShellSurfaceContext surface;
  @override
  ConsumerState<SidebarEdgeView> createState() => _SidebarEdgeViewState();
}

class _SidebarEdgeViewState extends ConsumerState<SidebarEdgeView>
    with _Surroundings {
  @override
  ShellSurfaceContext get surface => widget.surface;

  late final OldNames _oldNames;

  @override
  void initState() {
    super.initState();
    _oldNames = OldNames(ProviderScope.containerOf(context, listen: false));
  }

  @override
  void dispose() {
    _oldNames.close();
    super.dispose();
  }

  /// Every output runs this; the first one saves the original and the others
  /// then find it. Settings that are not loaded yet are never touched.
  void claimDashboardHover() {
    if (!mounted ||
        !edgeOpens.read(ref.read(shellSettingsProvider)) ||
        ref.read(shellSettingsSyncStatusProvider).phase !=
            ShellSettingsSyncPhase.ready) {
      return;
    }
    _oldNames.copy();
    claimDashboardHoverOnce(
      ref.read(shellSettingsProvider),
      ref.read(shellSettingsProvider.notifier),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = edgeOpens.watch(ref);
    final hide = hideFullscreen.watch(ref);
    final layout = ref.watch(displayLayoutProvider);
    final fullscreen = ref.watch(_anyFullscreen);
    final overFullscreen = ref.watch(
      shellSettingsProvider.select((s) => s.overlays.openOverFullscreen),
    );
    final claimed = ref.watch(
      shellSettingsProvider.select(dashboardHoverClaimed),
    );
    final phase = ref.watch(
      shellSettingsSyncStatusProvider.select((s) => s.phase),
    );
    if (enabled && !claimed && phase == ShellSettingsSyncPhase.ready) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => claimDashboardHover(),
      );
    }
    final resting =
        !enabled ||
        environment.output.inputOnly ||
        environment.locked ||
        environment.overview ||
        environment.wallpaperSelectorVisible ||
        (hide && fullscreen) ||
        // The user's own rule for screen edges over a fullscreen window.
        (environment.fullscreen && !overFullscreen);
    return ListenableBuilder(
      listenable: sidebar,
      builder: (context, _) => resting || sidebar.opened
          ? const SizedBox.shrink()
          : Stack(
              children: [
                Positioned.fromRect(
                  rect: stripRect(
                    environment,
                    panelInsets(environment, layout),
                  ),
                  child: EdgeStrip(
                    onOpen: () => sidebar.open(
                      environment.output.monitorId,
                      byEdge: true,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The control of a running recording. It has a surface of its own, because it
/// has to stay when the sidebar goes.
@Provides(ShellSurface)
class RecordingSurface implements ShellSurface {
  const RecordingSurface();
  @override
  String get id => 'licorice_nook_bar.recording';
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment e) =>
      _place(e, e.output.logicalRect);

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      RecordingView(surface: surface);
}

class RecordingView extends ConsumerStatefulWidget {
  const RecordingView({super.key, required this.surface});
  final ShellSurfaceContext surface;
  @override
  ConsumerState<RecordingView> createState() => _RecordingViewState();
}

class _RecordingViewState extends ConsumerState<RecordingView>
    with _Surroundings {
  @override
  ShellSurfaceContext get surface => widget.surface;

  @override
  Widget build(BuildContext context) {
    final monitor = environment.output.monitorId;
    final here = ref.watch(
      recordingProvider.select((s) => s.monitor == monitor),
    );
    if (!here) return const SizedBox.shrink();
    return SidebarTheme(
      child: RecordingControlFrame(
        environment: environment,
        layout: ref.watch(displayLayoutProvider),
      ),
    );
  }
}
