// SPDX-License-Identifier: GPL-3.0-only
/// The panel: its theme, its page and the screens over it.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/materials.dart';
import 'package:denial_flutter_sdk/applications.dart' show runtimePathsProvider;
import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/services.dart'
    show LaunchableApplication, ShellServices;
import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner.dart';
import 'banner_media.dart';
import 'banner_picker.dart';
import 'banner_video.dart';
import 'capture_control.dart';
import 'capture_controller.dart';
import 'capture_files.dart' show CaptureProblem;
import 'capture_screen.dart';
import 'connections_screen.dart';
import 'controls.dart';
import 'denial_profile.dart';
import 'footer.dart';
import 'header.dart';
import 'levels.dart';
import 'look.dart';
import 'lyrics.dart';
import 'media_section.dart';
import 'notifications.dart';
import 'options.dart';
import 'page_layout.dart';
import 'panel_area.dart';
import 'power.dart';
import 'preferences.dart';
import 'quick_buttons.dart';
import 'recording_controller.dart';
import 'slide.dart';
import 'smooth.dart';
import 'sound_screen.dart';
import 'state.dart';

/// The screens that open over the page.
enum SidebarScreen {
  preferences,
  banner,
  power,
  capture,
  output,
  input,
  wifi,
  bluetooth,
  profile,
  notifications,
  players,

  /// Sidebar preferences at Online lyrics, which says what they send.
  lyrics,
}

/// Denial Settings in the application catalog, whose ids are the names of
/// desktop entries, extension included.
bool isDenialSettings(LaunchableApplication app) =>
    app.appId.toLowerCase() == 'org.denialwm.settings.desktop';

/// All helpers and descendants inherit the same plugin-local semantic theme.
ThemeData sidebarTheme(ThemeData base, double dpr, {SidebarLook? look}) {
  look ??= SidebarLook(colors: base.colorScheme, dpr: dpr);
  final colors = look.colors;
  return base.copyWith(
    colorScheme: colors,
    extensions: [...base.extensions.values, look],
    tooltipTheme: TooltipThemeData(
      waitDuration: Duration.zero,
      preferBelow: false,
      decoration: SmoothBox(
        color: colors.inverseSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: TextStyle(fontSize: 12, color: colors.onInverseSurface),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(4),
      radius: const Radius.circular(2),
      thumbColor: WidgetStatePropertyAll(
        colors.onSurfaceVariant.withValues(alpha: 0.6),
      ),
      minThumbLength: 64,
    ),
  );
}

/// [sidebarTheme] with what the user set and the screen this is on, which may
/// not be the first one.
class SidebarTheme extends ConsumerWidget {
  const SidebarTheme({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = context.applicationTheme.materialTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final look = SidebarLook.from(
      ShellTheme.of(context),
      base.colorScheme,
      transparency: ref.watch(shellSettingsProvider.select(ownTransparency)),
      blur: blur.watch(ref),
      dpr: dpr,
    );
    return Theme(
      data: sidebarTheme(base, dpr, look: look),
      child: child,
    );
  }
}

class SidebarPanel extends StatelessWidget {
  const SidebarPanel({
    super.key,
    required this.services,
    this.initialScreen,
    this.lyricsClient,
    this.monitorId,
    this.fade = const SlideFade(),
  });
  final ShellServices services;
  final SidebarScreen? initialScreen;
  final LyricsClient? lyricsClient;
  final int? monitorId;
  final SlideFade fade;
  @override
  Widget build(BuildContext context) => Shortcuts(
    // Denial's shell has no app widget, which would bring these.
    shortcuts: WidgetsApp.defaultShortcuts,
    child: Actions(
      actions: WidgetsApp.defaultActions,
      child: SidebarTheme(
        child: _Glass(
          fade: fade,
          child: RepaintBoundary(
            // Nothing in the panel reaches its corners but the shade of a
            // dialog, which has the same corners.
            child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.hardEdge,
              child: _SidebarContent(
                services: services,
                initialScreen: initialScreen,
                lyricsClient: lyricsClient,
                monitorId: monitorId,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The panel's blur, color and outline under [child].
class _Glass extends StatelessWidget {
  const _Glass({required this.fade, required this.child});
  final SlideFade fade;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final radius = look.radius(19);
    return ShellBackdropBlur(
      separateChild: true,
      strength: look.blur,
      borderRadius: radius,
      opacity: fade.content,
      backdropOpacity: fade.backdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: fade.fill,
            child: DecoratedBox(
              decoration: SmoothBox(
                color: look.panel,
                border: switch (look.hairline) {
                  null => null,
                  final color => Border.all(color: color, width: look.pixel),
                },
                borderRadius: radius,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _SidebarContent extends ConsumerStatefulWidget {
  const _SidebarContent({
    required this.services,
    this.initialScreen,
    this.lyricsClient,
    this.monitorId,
  });
  final ShellServices services;
  final SidebarScreen? initialScreen;
  final LyricsClient? lyricsClient;
  final int? monitorId;
  @override
  ConsumerState<_SidebarContent> createState() => _SidebarContentState();
}

class _SidebarContentState extends ConsumerState<_SidebarContent> {
  String? notice;
  bool footerOpen = false;

  /// The room of the last frame. A page that is resized does not animate.
  double? room;
  final scroll = ScrollController();
  Future<void> run(FutureOr<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) note('Action failed: $e');
    }
  }

  void note(String text) => setState(() => notice = text);

  final root = FocusNode(debugLabel: 'Sidebar');
  final first = FocusNode(debugLabel: 'Sidebar preferences');

  /// Open screens, the last on top, each with what had the focus before it.
  final screens = <({SidebarScreen screen, FocusNode? origin})>[];

  late final player = PlayerModel(
    ref,
    widget.services,
    widget.lyricsClient ?? ref.read(lyricsClientProvider),
    onError: note,
  );

  /// What the player's height is taken from. It waits while the pointer is on
  /// the notifications, so that nothing moves away from a click.
  LyricsPhase lyricsPhase = LyricsPhase.hidden;
  bool overNotifications = false;
  bool footerWasOpen = false;

  /// Whether there is a player, whose card is higher than the one without.
  bool playing = false;

  /// The card builds itself. The page only follows its height.
  void playerChanged() {
    final before = (playing, lyricsPhase);
    settleLyrics();
    if (before != (playing, lyricsPhase)) setState(() {});
  }

  void settleLyrics() {
    playing = player.media != null;
    final hidden = player.settled == LyricsPhase.hidden;
    if (overNotifications &&
        !hidden &&
        lyricsPhase != LyricsPhase.hidden &&
        lyricsPhase != LyricsPhase.off &&
        player.settled != LyricsPhase.off) {
      return;
    }
    lyricsPhase = player.settled;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialScreen case final screen?) {
      screens.add((screen: screen, origin: null));
    }
    settleLyrics();
    player.addListener(playerChanged);
    HardwareKeyboard.instance.addHandler(watchKeys);
    sidebar.addListener(opened);
    if (requested() case final screen?) {
      screens.add((screen: screen, origin: null));
    }
    focusFirst();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(watchKeys);
    sidebar.removeListener(opened);
    player.dispose();
    scroll.dispose();
    root.dispose();
    first.dispose();
    super.dispose();
  }

  /// Notes that the keyboard is in use, and leaves the key to others.
  bool watchKeys(KeyEvent event) {
    if (event is KeyDownEvent && navigationKeys.contains(event.logicalKey)) {
      keyboardNavigation.value = true;
    }
    return false;
  }

  void opened() {
    final screen = requested();
    if (screen != null && screens.lastOrNull?.screen != screen) push(screen);
    focusFirst();
  }

  /// The screen that the panel was opened for, only once.
  SidebarScreen? requested() {
    final screen = sidebar.atCapture
        ? SidebarScreen.capture
        : sidebar.atBanner
        ? SidebarScreen.banner
        : null;
    sidebar.atCapture = sidebar.atBanner = false;
    return screen;
  }

  /// A shortcut puts the focus on the first button, where it can be seen.
  void focusFirst() {
    if (!sidebar.opened || !sidebar.byShortcut) return;
    sidebar.byShortcut = false;
    // Not while the panel is being built: the recording chip may be listening.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        keyboardNavigation.value = true;
        if (screens.isEmpty) first.requestFocus();
      })
      ..ensureVisualUpdate();
  }

  void push(SidebarScreen screen) => setState(() {
    if (screen == SidebarScreen.banner && bannerProblem != null) {
      ref.read(seenBannerProblem).key = bannerKey(
        banner.read(ref.read(shellSettingsProvider)),
      );
    }
    screens.add((screen: screen, origin: FocusManager.instance.primaryFocus));
  });

  /// Closes the top screen and gives the focus back to what opened it.
  void pop() {
    if (screens.isEmpty) return;
    final origin = screens.last.origin;
    setState(screens.removeLast);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (origin?.context?.mounted ?? false) {
        origin!.requestFocus();
      } else if (screens.isEmpty) {
        root.requestFocus();
      }
    });
  }

  Future<void> openSettings() => run(() async {
    final match = ref
        .read(widget.services.applications)
        .where(isDenialSettings)
        .firstOrNull;
    final opened =
        match != null && await widget.services.launchApplication(match.id);
    if (!opened && mounted) {
      note('Denial Settings is unavailable.');
    }
  });

  String name() => shownName(
    profileName.watch(ref),
    ref.watch(denialProfileProvider),
    ref.watch(startupEnvironmentProvider).values,
  );

  /// The wallpaper of the monitor the panel is on.
  WallpaperResource wallpaper() {
    final name = ref.watch(
      displayLayoutProvider.select(
        (layout) => outputOf(layout, widget.monitorId)?.name,
      ),
    );
    return ref.watch(
      wallpaperControllerProvider.select(
        (s) => s.assignment.forOutput(name ?? ''),
      ),
    );
  }

  /// What is wrong with the banner now, and how often another was chosen.
  BannerProblem? bannerProblem;
  int bannerRound = 0;

  BannerChoice bannerChoice() =>
      BannerChoice.decode(banner.watch(ref), bannerStyle.watch(ref));

  final area = GlobalKey();
  final captureButtons = GlobalKey();

  /// Where the capture menu belongs, and what had the focus before it.
  Rect menuAnchor = Rect.zero;
  FocusNode? menuOrigin;
  bool menuOpen = false;

  void openMenu() {
    final buttons = captureButtons.currentContext?.findRenderObject();
    final whole = area.currentContext?.findRenderObject();
    if (menuOpen || buttons is! RenderBox || whole is! RenderBox) return;
    setState(() {
      menuAnchor =
          buttons.localToGlobal(Offset.zero, ancestor: whole) & buttons.size;
      menuOrigin = FocusManager.instance.primaryFocus;
      menuOpen = true;
    });
  }

  void closeMenu() {
    if (!menuOpen) return;
    setState(() => menuOpen = false);
    final origin = menuOrigin;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (origin?.context?.mounted ?? false ? origin! : root).requestFocus();
    });
  }

  void capture() {
    closeMenu();
    final monitor = outputOf(ref.read(displayLayoutProvider), widget.monitorId);
    final colors = regionColors(SidebarLook.of(context));
    unawaited(
      ref.read(captureProvider).mode == CaptureMode.record
          ? ref
                .read(recordingProvider.notifier)
                .start(monitor: monitor?.monitorId, colors: colors)
          : ref
                .read(captureProvider.notifier)
                .screenshot(monitor: monitor?.name, colors: colors),
    );
  }

  /// What stopped a capture before the panel left is said in the panel.
  void captureProblem(CaptureProblem? before, CaptureProblem? problem) {
    if (problem == null || !sidebar.opened) return;
    if (screens.lastOrNull?.screen != SidebarScreen.capture) {
      push(SidebarScreen.capture);
    }
  }

  String bannerKey(String path) => '${bannerProblem?.name}|$path';

  Widget header({required bool narrow}) => HeaderCard(
    narrow: narrow,
    banner: BannerImage(
      key: ValueKey(bannerRound),
      choice: bannerChoice(),
      fallback: wallpaper(),
      onProblem: (problem) => setState(() => bannerProblem = problem),
    ),
    photo: const ProfilePhoto(),
    name: name(),
    first: first,
    problem: bannerKey(banner.watch(ref)) == ref.read(seenBannerProblem).key
        ? null
        : bannerProblem,
    onBanner: () => push(SidebarScreen.banner),
    onPreferences: () => push(SidebarScreen.preferences),
    onSettings: openSettings,
    onPower: () => push(SidebarScreen.power),
    capture: CaptureControl(
      key: captureButtons,
      onCapture: capture,
      onMenu: openMenu,
      onSettings: () => push(SidebarScreen.capture),
    ),
  );

  void chooseBanner(BannerChoice choice) {
    bannerStyle.save(ref, choice.encode());
    banner.save(ref, choice.path);
    unawaited(
      removeBannerFrames(
        ref.read(runtimePathsProvider).cacheHome,
        keep: choice.frame,
      ),
    );
    // Looks at the file again, also when it is the same.
    ref.invalidate(bannerFileProvider(choice.path));
    bannerProblem = null;
    bannerRound++;
    pop();
  }

  Widget screen(SidebarScreen screen) => switch (screen) {
    SidebarScreen.preferences || SidebarScreen.lyrics => PreferencesScreen(
      atLyrics: screen == SidebarScreen.lyrics,
      onBanner: () => push(SidebarScreen.banner),
      onCapture: () => push(SidebarScreen.capture),
      onDone: pop,
    ),
    SidebarScreen.capture => CaptureScreen(onDone: pop),
    SidebarScreen.banner => BannerPicker(
      current: bannerChoice(),
      header: (picture, height) => HeaderCard(
        bannerHeight: height,
        banner: picture,
        photo: const ProfilePhoto(),
        name: name(),
        onBanner: () {},
        onPreferences: () {},
        onSettings: () {},
        onPower: () {},
        capture: CaptureControl(
          onCapture: () {},
          onMenu: () {},
          onSettings: () {},
        ),
      ),
      onChoose: chooseBanner,
      onCancel: pop,
    ),
    SidebarScreen.power => PowerScreen(onDone: pop),
    SidebarScreen.output || SidebarScreen.input => SoundScreen(
      services: widget.services,
      input: screen == SidebarScreen.input,
      onSettings: openSettings,
      onDone: pop,
    ),
    SidebarScreen.wifi || SidebarScreen.bluetooth => ConnectionsScreen(
      bluetooth: screen == SidebarScreen.bluetooth,
      onDone: pop,
    ),
    SidebarScreen.profile => ProfileScreen(onDone: pop),
    SidebarScreen.notifications => NotificationsScreen(
      services: widget.services,
      onDone: pop,
      onNotice: note,
    ),
    SidebarScreen.players => PlayersScreen(model: player, onDone: pop),
  };

  @override
  Widget build(BuildContext context) {
    final covered = screens.isNotEmpty;
    ref.listen<CaptureProblem?>(
      captureProvider.select((s) => s.problem),
      captureProblem,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => menuOpen
            ? closeMenu()
            : covered
            ? pop()
            : sidebar.close(),
      },
      child: Focus(
        focusNode: root,
        autofocus: true,
        child: Stack(
          key: area,
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: covered || menuOpen,
              child: ExcludeSemantics(
                excluding: covered,
                child: IgnorePointer(
                  ignoring: covered,
                  child: TickerMode(
                    // Nothing under a screen moves.
                    enabled: !covered,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: LayoutBuilder(builder: cards),
                    ),
                  ),
                ),
              ),
            ),
            CaptureMenu(open: menuOpen, anchor: menuAnchor, onClose: closeMenu),
            if (covered)
              ScreenOverlay(
                key: ValueKey(screens.length),
                onDismiss: pop,
                child: screen(screens.last.screen),
              ),
            if (notice case final text?)
              Positioned(
                left: 18,
                right: 18,
                bottom: 18,
                child: _Notice(
                  text,
                  onClose: () => setState(() => notice = null),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The heights the cards want, with the text size the user has.
  PageParts parts(double width) {
    final scale = MediaQuery.textScalerOf(context).scale;
    double atLeast(double least, double height) => max(least, height);
    final profile = atLeast(48, scale(16) * 1.3 + scale(12) * 1.4 + 12);
    final row = this.row;
    // A group is its text or its icon, with 8 above and below.
    final group = atLeast(54, scale(15) * 1.3 + scale(14) * 1.35 + 16);
    return PageParts(
      profile: profile + (width < narrowHeader ? captureRow : 0),
      sliders: 124,
      buttons: 16 + 2 * tile + 12 + row,
      listMinimum: 8 + group + 2 + 6 + row + 8,
      summary: row + 8,
      player: sizes.card(player),
      lyrics: sizes.lyrics(lyricsPhase),
      lyricsSmall: sizes.small,
      footer: footerOpen ? 244 + (scale(12) - 12) * 6 : footerRow,
      footerOpen: footerOpen,
    );
  }

  PlayerSizes get sizes => PlayerSizes(MediaQuery.textScalerOf(context).scale);

  double get footerRow =>
      max(44, MediaQuery.textScalerOf(context).scale(14) * 1.5 + 8);

  double get tile {
    final scale = MediaQuery.textScalerOf(context).scale;
    return max(56, (scale(13) + scale(12)) * 1.3 + 8);
  }

  double get row =>
      max(36, MediaQuery.textScalerOf(context).scale(13) * 1.5 + 8);

  Widget cards(BuildContext context, BoxConstraints bounds) {
    final height = bounds.maxHeight;
    final wanted = parts(bounds.maxWidth);
    final below = wanted.summary + wanted.player + wanted.footer + 3 * cardGap;
    // With so little room, everything scrolls together.
    final all = height - below < 120;
    final target = PageLayout.of(all ? below + 1000 : height, wanted);
    final resized = room != height;
    room = height;
    final toggled = footerOpen != footerWasOpen;
    footerWasOpen = footerOpen;
    // Only the heights move, so the cards are built here and not for every
    // frame. The levels are dragged, so they paint by themselves, and, given
    // their whole size, lay out by themselves too. The cards below them sit at
    // fractions of a pixel, where a layer of their own would move their edges.
    final head = RepaintBoundary(
      child: header(narrow: bounds.maxWidth < narrowHeader),
    );
    final levels = SizedBox(
      height: wanted.sliders,
      child: RepaintBoundary(
        // Has its own build scope: without it, a step lays out the page.
        child: LayoutBuilder(
          builder: (context, _) => LevelsCard(
            services: widget.services,
            monitorId: widget.monitorId,
          ),
        ),
      ),
    );
    final buttons = SizedBox(
      height: wanted.buttons,
      child: QuickButtons(
        services: widget.services,
        tileHeight: tile,
        rowHeight: row,
        onOutput: () => push(SidebarScreen.output),
        onInput: () => push(SidebarScreen.input),
        onWifi: () => push(SidebarScreen.wifi),
        onBluetooth: () => push(SidebarScreen.bluetooth),
        onProfiles: () => push(SidebarScreen.profile),
      ),
    );
    final notifications = _kept(
      (bool list) => MouseRegion(
        onEnter: (_) => overNotifications = true,
        onExit: (_) {
          overNotifications = false;
          playerChanged();
        },
        child: NotificationsCard(
          services: widget.services,
          list: list,
          rowHeight: row,
          onOpen: () => push(SidebarScreen.notifications),
          onNotice: note,
        ),
      ),
    );
    final playerCard = _kept(
      (double lyrics) => PlayerCard(
        model: player,
        sizes: sizes,
        area: lyrics,
        onPlayers: () => push(SidebarScreen.players),
        onPreferences: () => push(SidebarScreen.lyrics),
      ),
    );
    final footer = SidebarFooter(
      open: footerOpen,
      rowHeight: footerRow,
      openHeight: wanted.footer,
      onToggle: () => setState(() => footerOpen = !footerOpen),
    );
    return TweenAnimationBuilder(
      tween: _LayoutTween(end: target),
      duration: resized ? Duration.zero : motion(context, toggled ? 350 : 300),
      curve: Motion.md3Emphasized,
      builder: (context, layout, _) {
        final top = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: cardGap,
          children: [
            SizedBox(height: layout.banner + wanted.profile, child: head),
            levels,
            buttons,
          ],
        );
        final bottom = [
          SizedBox(
            height: all ? wanted.summary : layout.notifications,
            child: notifications(
              !all && layout.list && layout.notifications > 90,
            ),
          ),
          SizedBox(height: layout.player, child: playerCard(layout.lyrics)),
          SizedBox(height: layout.footer, child: footer),
        ];
        if (all) {
          return ListView(
            controller: scroll,
            padding: EdgeInsets.zero,
            children: [
              top,
              for (final card in bottom) ...[
                const SizedBox(height: cardGap),
                card,
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // Straight, as a round cut would take the smooth edge of the
              // first card away.
              child: ClipRect(
                child: Scrollbar(
                  controller: scroll,
                  child: SingleChildScrollView(controller: scroll, child: top),
                ),
              ),
            ),
            for (final card in bottom) ...[
              const SizedBox(height: cardGap),
              card,
            ],
          ],
        );
      },
    );
  }
}

/// The widget that [build] makes, which stays the same one while its [T] does.
Widget Function(T) _kept<T>(Widget Function(T) build) {
  (T, Widget)? last;
  return (value) {
    final kept = last;
    if (kept != null && kept.$1 == value) return kept.$2;
    final made = build(value);
    last = (value, made);
    return made;
  };
}

class _LayoutTween extends Tween<PageLayout> {
  _LayoutTween({super.end});
  @override
  PageLayout lerp(double t) => PageLayout.lerp(begin!, end!, t);
}

/// What went wrong, over the page until it is closed.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.onClose});
  final String text;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: SmoothBox(
          color: look.colors.inverseSurface,
          borderRadius: look.radius(17),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: look.colors.onInverseSurface,
                ),
              ),
            ),
            RoundButton(
              Icons.close,
              'Close message',
              onClose,
              foreground: look.colors.onInverseSurface,
            ),
          ],
        ),
      ),
    );
  }
}
