// SPDX-License-Identifier: GPL-3.0-only
/// Colors, opacities and radii of the sidebar, all taken from Denial's theme.
library;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG contrast between two opaque colors, from 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// The least opacity of a card and the panel under it, taken together. A
/// sharp background disturbs text more than a blurred one. Below 0.81 small
/// text gets hard to read over plain white.
const blurredFloor = 0.81;
const sharpFloor = 0.94;

/// The opacity of a card over a panel of opacity [panel], so that both
/// together reach [floor] however transparent the panel is.
double cardOpacityOver(double panel, double floor) =>
    panel >= 1 ? 1 : (1 - (1 - floor) / (1 - panel)).clamp(0.0, 1.0);

class SidebarLook extends ThemeExtension<SidebarLook> {
  SidebarLook({
    required ColorScheme colors,
    this.panelOpacity = 1,
    this.cardOpacity = 1,
    this.blur = 0,
    this.radiusScale = 1,
    this.dpr = 1,
    this.hairline,
  }) : colors = colors.copyWith(
         // Cards let the background through, so quiet text is less quiet.
         onSurfaceVariant: Color.lerp(
           colors.onSurfaceVariant,
           colors.onSurface,
           0.6,
         ),
       );

  /// [transparency] and [blur] in percent, as the user set them. Without a
  /// [transparency] the panel is as see-through as Denial's own panels.
  factory SidebarLook.from(
    ShellThemeData shell,
    ColorScheme colors, {
    required double? transparency,
    required double blur,
    required double dpr,
  }) {
    final strength = shell.backdropBlurEnabled ? blur / 100 : 0.0;
    final panel = transparency == null
        ? shell.effectivePanelOpacity
        : 1 - transparency / 100;
    return SidebarLook(
      colors: colors,
      panelOpacity: panel,
      cardOpacity: cardOpacityOver(
        panel,
        strength > 0 ? blurredFloor : sharpFloor,
      ),
      blur: strength,
      radiusScale: shell.cornerRadiusScale,
      dpr: dpr,
      // Denial's glass draws its own bright rim.
      hairline: shell.transparencyMode == ShellTransparencyMode.glass
          ? null
          : shell.colors.hairline,
    );
  }

  final ColorScheme colors;
  final double panelOpacity;
  final double cardOpacity;

  /// From 0 to 1, a share of the system's own blur.
  final double blur;
  final double radiusScale;

  /// Device pixels per logical pixel on the screen the panel is on.
  final double dpr;

  /// The outline of the panel, or null when the system draws one.
  final Color? hairline;

  /// An opaque look when a widget is used outside of the panel.
  static SidebarLook of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<SidebarLook>() ??
        SidebarLook(
          colors: theme.colorScheme,
          dpr: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
        );
  }

  /// One device pixel.
  double get pixel => 1 / dpr;

  /// Ends on a whole device pixel, which keeps the curve even.
  double r(double radius) => (radius * radiusScale * dpr).round() / dpr;
  BorderRadius radius(double radius) => BorderRadius.circular(r(radius));

  late final Color panel = colors.surface.withValues(alpha: panelOpacity);
  late final Color card = colors.surfaceContainerLow.withValues(
    alpha: cardOpacity,
  );

  /// A button, group or field on a card. A tint of what is under it.
  late final Color block = colors.onSurface.withValues(alpha: 0.08);

  /// An item inside a block.
  late final Color item = colors.onSurface.withValues(alpha: 0.06);

  /// The theme's primary color, unless it hardly shows on a block.
  late final bool _primaryShows =
      contrast(colors.primary, colors.surfaceContainerHigh) >= 3;
  Color get accent =>
      _primaryShows ? colors.primary : colors.onPrimaryContainer;
  Color get onAccent =>
      _primaryShows ? colors.onPrimary : colors.primaryContainer;

  /// Equal looks keep the theme equal, which then builds nothing again.
  @override
  bool operator ==(Object other) =>
      other is SidebarLook &&
      other.colors == colors &&
      other.panelOpacity == panelOpacity &&
      other.cardOpacity == cardOpacity &&
      other.blur == blur &&
      other.radiusScale == radiusScale &&
      other.dpr == dpr &&
      other.hairline == hairline;
  @override
  int get hashCode => Object.hash(
    colors,
    panelOpacity,
    cardOpacity,
    blur,
    radiusScale,
    dpr,
    hairline,
  );

  @override
  SidebarLook copyWith() => this;
  @override
  SidebarLook lerp(SidebarLook? other, double t) =>
      t < 0.5 || other == null ? this : other;
}
