// SPDX-License-Identifier: GPL-3.0-only
/// A conflict is offered to the person, never silently reclaimed.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'dashboard_hover.dart';
import 'look.dart';
import 'options.dart';
import 'smooth.dart';

const dashboardOfferDismissed = SwitchOption(
  'licorice_nook_bar.dashboardOfferDismissed',
);

const _text = 'The Denial dashboard opens from this edge too.';
const _action = 'Turn off dashboard edge';
const _style = TextStyle(fontSize: 13, height: 20 / 13);

class DashboardOffer extends ConsumerStatefulWidget {
  const DashboardOffer({super.key, this.room = Size.infinite});

  /// It is whole in here or not shown: Sidebar preferences has the same button.
  final Size room;
  @override
  ConsumerState<DashboardOffer> createState() => _OfferState();
}

class _OfferState extends ConsumerState<DashboardOffer> {
  bool undo = false;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  double _height(BuildContext context, String text, TextStyle style, double w) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(0, w));
    final height = painter.height;
    painter.dispose();
    return height;
  }

  bool _fits(BuildContext context) {
    if (!widget.room.isFinite) return true;
    // Beside the text: the ends, the icon with its gap, and Dismiss.
    final width = widget.room.width - 16 - 30 - 40;
    final button = _height(
      context,
      _action,
      const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      width - 32,
    );
    return 18 +
            20 +
            _height(context, _text, _style, width) +
            math.max(36, button) <=
        widget.room.height;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shellSettingsProvider.select(dashboardHoverEnabled), (
      previous,
      enabled,
    ) {
      if (previous == true && !enabled) {
        dashboardOfferDismissed.save(ref, false);
      }
    });
    final look = SidebarLook.of(context);
    final show =
        ref.watch(
          shellSettingsProvider.select(
            (settings) =>
                edgeOpens.read(settings) &&
                dashboardHoverClaimed(settings) &&
                dashboardHoverEnabled(settings) &&
                settings.overlays.dashboard.anchor.horizontal == -1 &&
                !dashboardOfferDismissed.read(settings),
          ),
        ) &&
        ref.watch(shellSettingsSyncStatusProvider.select((s) => s.phase)) ==
            ShellSettingsSyncPhase.ready;
    if (!(show || undo) || !_fits(context)) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
      decoration: SmoothBox(color: look.block, borderRadius: look.radius(17)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Icon(Icons.dashboard_outlined, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Semantics(
                    liveRegion: undo,
                    child: Text(
                      undo ? 'Dashboard edge turned off.' : _text,
                      style: _style,
                    ),
                  ),
                ),
                undo
                    ? PillButton('Undo', () {
                        restoreDashboardHover(
                          ref.read(shellSettingsProvider),
                          ref.read(shellSettingsProvider.notifier),
                        );
                        timer?.cancel();
                        setState(() => undo = false);
                      })
                    : PillButton(_action, () {
                        turnOffDashboardHover(
                          ref.read(shellSettingsProvider),
                          ref.read(shellSettingsProvider.notifier),
                        );
                        setState(() => undo = true);
                        timer?.cancel();
                        timer = Timer(const Duration(seconds: 5), () {
                          if (mounted) setState(() => undo = false);
                        });
                      }),
              ],
            ),
          ),
          if (!undo)
            RoundButton(
              Icons.close,
              'Dismiss',
              () => dashboardOfferDismissed.save(ref, true),
              size: 40,
              iconSize: 18,
            ),
        ],
      ),
    );
  }
}
