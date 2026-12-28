// SPDX-License-Identifier: GPL-3.0-only
/// What was saved as `denial_sidebar` is kept under the new name.
library;

import 'dart:io';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licorice_nook_bar/banner_media.dart';
import 'package:licorice_nook_bar/dashboard_hover.dart';
import 'package:licorice_nook_bar/licorice_nook_bar.dart';
import 'package:licorice_nook_bar/old_names.dart';

import 'edge_test.dart' show MemoryStore, Scene, started;

class Keys extends ShortcutConfigurationController {
  Keys(this.bindings, {required this.listed});
  List<DenialShortcutBinding> bindings;
  List<String> listed;

  ShortcutConfigurationState get _now => ShortcutConfigurationState(
    loading: false,
    configuration: DenialShortcutConfiguration(
      revision: 1,
      shortcuts: bindings,
      supportedActions: const [],
      supportedInputs: const [],
      pluginActions: [
        for (final id in listed)
          PluginActionDescriptor(
            id: id,
            label: id,
            description: '',
            provider: '',
          ),
      ],
    ),
  );

  @override
  ShortcutConfigurationState build() => _now;

  void list(List<String> ids) {
    listed = ids;
    state = _now;
  }

  @override
  Future<bool> updateShortcut({
    required String existingShortcut,
    required DenialShortcutBinding shortcut,
  }) async {
    bindings = [
      for (final b in bindings) b.shortcut == existingShortcut ? shortcut : b,
    ];
    state = _now;
    return true;
  }

  Map<String, String> get targets => {
    for (final b in bindings)
      if (b.target case DenialShortcutPluginActionTarget(:final id))
        b.shortcut: id,
  };
}

DenialShortcutBinding key(String shortcut, String action) =>
    DenialShortcutBinding(
      shortcut: shortcut,
      target: DenialShortcutPluginActionTarget(action),
    );

Future<void> rest() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('all shortcuts move, once the new actions are there', () async {
    final keys = Keys(
      [
        key('Super+A', 'denial_sidebar.toggle'),
        key('Super+B', 'denial_sidebar.open'),
        key('Super+C', 'other.toggle'),
      ],
      listed: ['denial_sidebar.toggle', 'denial_sidebar.open'],
    );
    final c = ProviderContainer.test(
      overrides: [
        settingsStoreProvider.overrideWithValue(
          MemoryStore(const ShellSettings()),
        ),
        shortcutConfigurationProvider.overrideWith(() => keys),
      ],
    );
    final names = OldNames(c);
    await rest();
    // The old plugin still runs.
    expect(keys.targets['Super+A'], 'denial_sidebar.toggle');
    keys.list(['licorice_nook_bar.toggle', 'licorice_nook_bar.open']);
    await rest();
    expect(keys.targets, {
      'Super+A': 'licorice_nook_bar.toggle',
      'Super+B': 'licorice_nook_bar.open',
      'Super+C': 'other.toggle',
    });
    names.close();
  });

  testWidgets('the options are kept and the dashboard edge is left alone', (
    t,
  ) async {
    // The user gave the edge back to the dashboard after the first use.
    final store = MemoryStore(
      const ShellSettings(
        plugins: ShellPluginSettings(
          values: {
            'denial_sidebar.dashboardHoverOriginal': 'on',
            'denial_sidebar.name': 'Ana',
            'denial_sidebar.onlineLyrics': true,
            'licorice_nook_bar.onlineLyrics': false,
          },
        ),
      ),
    );
    final hover = store.saved.overlays.dashboard.hoverTriggerEnabled;
    final c = started(store);
    final s = Scene(t, c);
    await s.show();
    await t.pump(const Duration(seconds: 1));
    final now = c.read(shellSettingsProvider);
    expect(profileName.read(now), 'Ana');
    expect(onlineLyrics.read(now), isFalse);
    expect(dashboardHoverOriginal.read(now), 'on');
    expect(now.overlays.dashboard.hoverTriggerEnabled, hover);
    await s.finish();
    c.dispose();
  });

  test(
    'the frames of a banner from before go too, except the one in use',
    () async {
      final cache = await Directory.systemTemp.createTemp('nook-names');
      addTearDown(() => cache.delete(recursive: true));
      final paths = [
        for (final name in ['denial_sidebar', 'licorice_nook_bar'])
          for (final n in [1, 2])
            '${cache.path}/denial/$name/banner/frame-$n.png',
      ];
      for (final path in paths) {
        await File(path).create(recursive: true);
      }
      await removeBannerFrames(cache.path, keep: paths.first);
      expect(
        [for (final path in paths) File(path).existsSync()],
        [true, false, false, false],
      );
    },
  );
}
