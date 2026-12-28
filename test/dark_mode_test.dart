// SPDX-License-Identifier: GPL-3.0-only
// The Dark mode button in each of Denial's transparency modes. Glass has an
// appearance of its own, which the color scheme does not change.
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:licorice_nook_bar/panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'page_test.dart' show open;
import 'panel_test.dart' as r;
import 'sidebar_test.dart' as base;

const dark = ShellGlassAppearance.dark, light = ShellGlassAppearance.light;
const preferDark = DesktopColorSchemePreference.preferDark;
const preferLight = DesktopColorSchemePreference.preferLight;

/// No field has its default value, so that a lost one shows.
const tuned = ShellGlassConfiguration(
  opacity: 0.31,
  windowOpacity: 0.62,
  appPanelOpacity: 0.73,
  blurSigma: 7,
  quality: 0.5,
  thickness: 21,
  refraction: 0.7,
  dispersion: 0.2,
  saturation: 1.4,
  tintStrength: 0.15,
  brightness: 0.05,
  lightAngle: 120,
  lightIntensity: 0.6,
  edgeStrength: 0.8,
  bevelWidthScale: 1.7,
  refractionDepthScale: 0.9,
  rimWidth: 2.5,
  rimFalloff: 0.6,
  oppositeLightStrength: 0.3,
);

void main() {
  setUpAll(base.loadReviewFonts);

  Future<ProviderContainer> show(
    WidgetTester t,
    ShellTransparencyMode mode, {
    ShellGlassAppearance glass = dark,
    DesktopColorSchemePreference scheme = preferDark,
  }) async {
    t.view
      ..physicalSize = const Size(450, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = r.container(populated: true);
    addTearDown(c.dispose);
    c.read(shellSettingsProvider.notifier)
      ..setTransparencyMode(mode)
      ..setGlassConfiguration(tuned.copyWith(appearance: glass))
      ..setColorSchemePreference(scheme);
    await t.pumpWidget(
      r.app(c, SidebarPanel(services: r.Services()), mode: mode),
    );
    await open(t);
    return c;
  }

  ShellAppearanceSettings now(ProviderContainer c) =>
      c.read(shellSettingsProvider).appearance;
  Finder button(bool on) => base.pressable('Dark mode, ${on ? 'on' : 'off'}');
  Future<void> press(WidgetTester t, bool from) async {
    await t.tap(button(from));
    await r.settle(t);
    expect(button(!from), findsOneWidget);
    expect(button(from), findsNothing);
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('Glass: there and back, with the apps', (t) async {
    final c = await show(t, ShellTransparencyMode.glass);
    await press(t, true);
    expect(now(c).glass, tuned.copyWith(appearance: light));
    expect(now(c).colorSchemePreference, preferLight);
    await press(t, false);
    expect(now(c).glass, tuned.copyWith(appearance: dark));
    expect(now(c).colorSchemePreference, preferDark);
    expect(now(c).transparencyMode, ShellTransparencyMode.glass);
    await done(t);
  });

  for (final mode in [ShellTransparencyMode.blur, ShellTransparencyMode.off]) {
    for (final glass in [dark, light]) {
      testWidgets('${mode.name}, ${glass.name} glass unused', (t) async {
        final c = await show(t, mode, glass: glass);
        await press(t, true);
        expect(now(c).colorSchemePreference, preferLight);
        await press(t, false);
        expect(now(c).colorSchemePreference, preferDark);
        // The glass waits as the user left it.
        expect(now(c).glass, tuned.copyWith(appearance: glass));
        expect(now(c).transparencyMode, mode);
        await done(t);
      });
    }
  }

  for (final (glass, scheme) in [(dark, preferLight), (light, preferDark)]) {
    testWidgets('Glass ${glass.name}, apps the other way', (t) async {
      final c = await show(
        t,
        ShellTransparencyMode.glass,
        glass: glass,
        scheme: scheme,
      );
      final on = glass == dark;
      // The button shows what Denial shows, and one press changes that.
      expect(button(on), findsOneWidget);
      await press(t, on);
      expect(now(c).glass, tuned.copyWith(appearance: on ? light : dark));
      expect(now(c).colorSchemePreference, on ? preferLight : preferDark);
      await done(t);
    });
  }

  testWidgets('A change in Denial Settings shows at once', (t) async {
    final c = await show(t, ShellTransparencyMode.glass);
    final settings = c.read(shellSettingsProvider.notifier);
    expect(button(true), findsOneWidget);
    settings.setGlassConfiguration(tuned.copyWith(appearance: light));
    await r.settle(t);
    expect(button(false), findsOneWidget);
    // In glass Denial does not follow this one.
    settings.setColorSchemePreference(preferLight);
    settings.setColorSchemePreference(preferDark);
    await r.settle(t);
    expect(button(false), findsOneWidget);
    // Without glass it does.
    settings.setTransparencyMode(ShellTransparencyMode.blur);
    await r.settle(t);
    expect(button(true), findsOneWidget);
    await done(t);
  });
}
