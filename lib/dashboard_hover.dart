// SPDX-License-Identifier: GPL-3.0-only
/// Turns off the hover edge of Denial's own dashboard once, and gives it back.
///
/// Only `hoverTriggerEnabled` ever changes. Anchor, size and margin are always
/// taken from the placement in use now.
library;

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';

/// The value found before the first change: `on`, `off`, or empty while this
/// plugin has never touched it. Written once, never replaced or cleared, so a
/// restart or a user who turns the hover back on is never overridden.
const dashboardHoverOriginal = TextOption(
  'licorice_nook_bar.dashboardHoverOriginal',
);

bool dashboardHoverEnabled(ShellSettings settings) =>
    settings.overlays.dashboard.hoverTriggerEnabled;

bool dashboardHoverClaimed(ShellSettings settings) =>
    dashboardHoverOriginal.read(settings).isNotEmpty;

/// What [restoreDashboardHover] would set.
bool dashboardHoverWasEnabled(ShellSettings settings) =>
    dashboardHoverOriginal.read(settings) != 'off';

void _setHover(
  ShellSettings settings,
  ShellSettingsController controller,
  bool enabled,
) {
  final placement = settings.overlays.dashboard;
  if (placement.hoverTriggerEnabled == enabled) return;
  controller.setOverlayPlacement(
    ShellOverlaySurface.dashboard,
    placement.copyWith(hoverTriggerEnabled: enabled),
  );
}

/// Saves the original first, then turns the hover off. Both go into the same
/// settings write. An original that is already saved stays as it is.
void turnOffDashboardHover(
  ShellSettings settings,
  ShellSettingsController controller,
) {
  if (!dashboardHoverClaimed(settings)) {
    controller.setPluginOption(
      dashboardHoverOriginal.id,
      dashboardHoverEnabled(settings) ? 'on' : 'off',
    );
  }
  _setHover(settings, controller, false);
}

/// The automatic step. Does nothing once an original was saved, whatever the
/// hover is now: after that only the user changes it.
void claimDashboardHoverOnce(
  ShellSettings settings,
  ShellSettingsController controller,
) {
  if (!dashboardHoverClaimed(settings)) {
    turnOffDashboardHover(settings, controller);
  }
}

void restoreDashboardHover(
  ShellSettings settings,
  ShellSettingsController controller,
) => _setHover(settings, controller, dashboardHoverWasEnabled(settings));
