/// Keeps its options and the shortcuts of its actions for someone who had this plugin as
/// `denial_sidebar`, its package name before Licorice Plugins.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _old = 'denial_sidebar.';
const _new = 'licorice_nook_bar.';

String _renamed(String id) => _new + id.substring(_old.length);

/// The values saved under an old name that have none under the new one yet.
Map<String, Object> optionsToCarryOver(Map<String, Object> saved) => {
  for (final MapEntry(:key, :value) in saved.entries)
    if (key.startsWith(_old) && !saved.containsKey(_renamed(key)))
      _renamed(key): value,
};

/// Works from the moment it is made until [close]. Every screen may have one:
/// a second one finds nothing left to do.
class OldNames {
  OldNames(this._container) {
    _subscriptions.add(
      // Not at once: whoever hears of this change after us would get the old
      // values last.
      _container.listen(
        shellSettingsProvider,
        (_, _) => scheduleMicrotask(copy),
      ),
    );
    _subscriptions.add(
      _container.listen(
        shortcutConfigurationProvider,
        (_, _) => scheduleMicrotask(_moveNext),
      ),
    );
    scheduleMicrotask(() {
      if (_closed) return;
      copy();
      unawaited(_moveNext());
    });
  }

  final ProviderContainer _container;
  final _subscriptions = <ProviderSubscription<Object?>>[];
  bool _closed = false;
  final _tries = <String, int>{};

  void close() {
    _closed = true;
    for (final subscription in _subscriptions) {
      subscription.close();
    }
  }

  bool _copying = false;

  /// For what must read the options before the next microtask, too. The old
  /// values stay, as Denial has no way to delete one. The new name wins from
  /// the first copy on.
  void copy() {
    if (_closed || _copying) return;
    final values = optionsToCarryOver(
      _container.read(shellSettingsProvider).plugins.values,
    );
    if (values.isEmpty) return;
    _copying = true;
    final controller = _container.read(shellSettingsProvider.notifier);
    values.forEach(controller.setPluginOption);
    _copying = false;
  }

  /// Points one key at the new action. The answer changes the list, which
  /// calls this again for the next one.
  Future<void> _moveNext() async {
    if (_closed) return;
    final state = _container.read(shortcutConfigurationProvider);
    final configuration = state.configuration;
    if (configuration == null || state.busy) return;
    final listed = {
      for (final action in configuration.pluginActions) action.id,
    };
    for (final DenialShortcutBinding(:shortcut, :target)
        in configuration.shortcuts) {
      if (target is! DenialShortcutPluginActionTarget) continue;
      if (!target.id.startsWith(_old)) continue;
      final id = _renamed(target.id);
      // While the old plugin still runs, the key is its own.
      if (listed.contains(target.id) || !listed.contains(id)) continue;
      final tries = _tries[shortcut] ?? 0;
      if (tries == 3) continue;
      _tries[shortcut] = tries + 1;
      await _container
          .read(shortcutConfigurationProvider.notifier)
          .updateShortcut(
            existingShortcut: shortcut,
            shortcut: DenialShortcutBinding(
              shortcut: shortcut,
              target: DenialShortcutPluginActionTarget(id),
            ),
          );
      return;
    }
  }
}
