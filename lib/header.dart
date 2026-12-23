// SPDX-License-Identifier: GPL-3.0-only
/// The first card: banner, photo, name, time since boot and three buttons.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_video.dart';
import 'capture_control.dart' show captureWidth;
import 'controls.dart';
import 'denial_profile.dart';
import 'look.dart';
import 'options.dart';
import 'smooth.dart';

/// Time since boot, or null when the system does not say.
final uptimeReaderProvider = Provider<Future<Duration?> Function()>(
  (_) => () async {
    try {
      return parseUptime(await File('/proc/uptime').readAsString());
    } on Object {
      return null;
    }
  },
);

Duration? parseUptime(String text) {
  final seconds = double.tryParse(text.split(' ').first.trim());
  return seconds == null || !seconds.isFinite || seconds < 0
      ? null
      : Duration(seconds: seconds.floor());
}

String uptimeLabel(Duration up) {
  final days = up.inDays, hours = up.inHours % 24, minutes = up.inMinutes % 60;
  return days > 0
      ? 'Up ${days}d ${hours}h'
      : up.inHours > 0
      ? 'Up ${hours}h ${minutes}m'
      : 'Up ${minutes}m';
}

/// Narrower than this, which only a very narrow monitor makes it, the capture
/// buttons go on a row of their own.
const narrowHeader = 360.0;
const captureRow = 44.0;

class HeaderCard extends StatelessWidget {
  const HeaderCard({
    super.key,
    required this.banner,
    required this.photo,
    required this.name,
    required this.onBanner,
    required this.onPreferences,
    required this.onSettings,
    required this.onPower,
    this.bannerHeight,
    this.narrow = false,
    this.capture,
    this.first,
    this.problem,
  });

  /// Null when the banner takes what is left of the height that is given.
  final double? bannerHeight;

  /// Whether the capture buttons go below. See [narrowHeader].
  final bool narrow;
  final Widget banner;
  final Widget photo;
  final String name;
  final VoidCallback onBanner;
  final VoidCallback onPreferences;
  final VoidCallback onSettings;
  final VoidCallback onPower;

  /// The capture buttons, [captureWidth] wide.
  final Widget? capture;

  /// The button that takes the focus when a shortcut opens the panel.
  final FocusNode? first;

  /// Why the banner is not the one that was chosen.
  final BannerProblem? problem;

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    // Two lines of text, or the 48 that the buttons and the photo need.
    final text = scaler.scale(16) * 1.3 + scaler.scale(12) * 1.4 + 12;
    final row = text > 48 ? text : 48.0;
    final beside = capture != null && !narrow;
    final low = row + (narrow ? captureRow : 0);
    final height = bannerHeight;
    return SidebarCard(
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: height == null ? null : height + low,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: low,
              child: _BannerButton(onTap: onBanner, child: banner),
            ),
            if (problem case final problem?)
              Positioned(
                left: 92,
                right: 48,
                top: 10,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: _ProblemLabel(problem, onBanner),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: low,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 12,
                    top: -28,
                    child: IgnorePointer(
                      child: Container(
                        width: 68,
                        height: 68,
                        padding: const EdgeInsets.all(3),
                        decoration: SmoothBox(
                          color: look.colors.surfaceContainerLow,
                          shape: BoxShape.circle,
                        ),
                        child: SmoothClip(
                          radius: BorderRadius.circular(31),
                          child: photo,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 86,
                    right: beside ? 234 : 130,
                    top: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EllipsisText(
                          name,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: look.colors.onSurface,
                          ),
                        ),
                        const UptimeText(),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Row(
                      children: [
                        RoundButton(
                          Icons.tune,
                          'Sidebar preferences',
                          onPreferences,
                          focusNode: first,
                        ),
                        RoundButton(
                          Icons.settings,
                          'Denial Settings',
                          onSettings,
                        ),
                        RoundButton(Icons.power_settings_new, 'Power', onPower),
                      ],
                    ),
                  ),
                  if (capture case final capture?)
                    Positioned(
                      right: beside ? 114 : 6,
                      top: beside ? 4 : row,
                      child: capture,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The photo in Denial's own profile, unless a file was set here.
class ProfilePhoto extends ConsumerWidget {
  const ProfilePhoto({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = avatar.watch(ref);
    final path = own.isEmpty
        ? ref.watch(denialProfileProvider).value?.photo ?? ''
        : own;
    final colors = Theme.of(context).colorScheme;
    final none = ColoredBox(
      color: colors.secondaryContainer,
      child: Icon(Icons.person, size: 32, color: colors.onSecondaryContainer),
    );
    return path.isEmpty
        ? none
        : Image.file(
            File(path),
            width: 60,
            height: 60,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => none,
          );
  }
}

/// What the user has not seen yet stays on the banner until the picker opens.
class SeenBannerProblem {
  String key = '';
}

final seenBannerProblem = Provider((_) => SeenBannerProblem());

class _ProblemLabel extends StatelessWidget {
  const _ProblemLabel(this.problem, this.onTap);
  final BannerProblem problem;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Pressable(
      label: '${problem.label}. Choose a banner',
      onTap: onTap,
      radius: 14,
      color: look.colors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(switch (problem) {
                BannerProblem.missing => Icons.link_off,
                BannerProblem.broken => Icons.broken_image_outlined,
                BannerProblem.unavailable => Icons.videocam_off_outlined,
              }, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  problem.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BannerButton extends StatefulWidget {
  const _BannerButton({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  State<_BannerButton> createState() => _BannerButtonState();
}

class _BannerButtonState extends State<_BannerButton> {
  bool shown = false;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: SmoothClip(
            radius: BorderRadius.vertical(top: Radius.circular(look.r(17))),
            child: widget.child,
          ),
        ),
        Pressable(
          label: 'Choose a banner',
          onTap: widget.onTap,
          radius: 17,
          foreground: look.colors.onSurface,
          onHover: (v) => setState(() => shown = v),
          child: Align(
            alignment: Alignment.topRight,
            child: AnimatedOpacity(
              duration: motion(context, 150),
              opacity: shown ? 1 : 0,
              child: Container(
                width: 32,
                height: 32,
                margin: const EdgeInsets.all(8),
                decoration: SmoothBox(
                  color: look.colors.surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.image_outlined, size: 18),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Read when the panel opens and once a minute until it closes.
class UptimeText extends ConsumerStatefulWidget {
  const UptimeText({super.key});
  @override
  ConsumerState<UptimeText> createState() => _UptimeTextState();
}

class _UptimeTextState extends ConsumerState<UptimeText> {
  Duration? up;
  late final Timer timer;

  Future<void> read() async {
    final value = await ref.read(uptimeReaderProvider)();
    if (mounted && value != up) setState(() => up = value);
  }

  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => read());
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    up == null ? '' : uptimeLabel(up!),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 12,
      height: 1.4,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}
