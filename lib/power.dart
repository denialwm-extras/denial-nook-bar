// SPDX-License-Identifier: GPL-3.0-only
/// The Power screen and its confirmation.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'look.dart';

String powerActionLabel(SessionPowerAction action) => switch (action) {
  SessionPowerAction.lock => 'Lock',
  SessionPowerAction.logout => 'Log out',
  SessionPowerAction.restartDenial => 'Restart Denial',
  SessionPowerAction.suspend => 'Sleep',
  SessionPowerAction.hibernate => 'Hibernate',
  SessionPowerAction.reboot => 'Restart',
  SessionPowerAction.powerOff => 'Shut down',
};

IconData _icon(SessionPowerAction action) => switch (action) {
  SessionPowerAction.lock => Icons.lock_outline,
  SessionPowerAction.logout => Icons.logout,
  SessionPowerAction.restartDenial => Icons.refresh,
  SessionPowerAction.suspend => Icons.bedtime_outlined,
  SessionPowerAction.hibernate => Icons.ac_unit,
  SessionPowerAction.reboot => Icons.restart_alt,
  SessionPowerAction.powerOff => Icons.power_settings_new,
};

/// A confirmation belongs to this screen's request, not to a later visit.
class PowerScreen extends ConsumerStatefulWidget {
  const PowerScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  ConsumerState<PowerScreen> createState() => _PowerScreenState();
}

class _PowerScreenState extends ConsumerState<PowerScreen> {
  ProviderSubscription<SessionPowerState>? _subscription;
  SessionPowerController? _controller;
  SessionPowerAction? _owned;
  String? _error;
  Future<void> request(SessionPowerAction action) async {
    final current = ref.read(sessionPowerProvider);
    if (current.busy || current.confirmationAction != null) return;
    _controller ??= ref.read(sessionPowerProvider.notifier);
    _subscription ??= ProviderScope.containerOf(context, listen: false).listen(
      sessionPowerProvider,
      (_, next) {
        if (next.confirmationAction == null) _owned = null;
      },
    );
    _owned = action;
    final done = await run(() => _controller!.request(action));
    final subscription = _subscription;
    if (subscription != null &&
        !subscription.closed &&
        subscription.read().confirmationAction != action) {
      _owned = null;
    }
    if (done) finish();
  }

  Future<void> confirm() async {
    if (await run(ref.read(sessionPowerProvider.notifier).confirm)) finish();
  }

  /// The action was sent and asks for nothing more.
  void finish() {
    if (!mounted) return;
    final state = ref.read(sessionPowerProvider);
    if (state.confirmationAction == null && state.error == null) {
      widget.onDone();
    }
  }

  Future<bool> run(Future<void> Function() action) async {
    if (_error != null) setState(() => _error = null);
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = 'Power action failed: $e');
      return false;
    }
  }

  @override
  void dispose() {
    final subscription = _subscription;
    final controller = _controller;
    final owned = _owned;
    // Provider writes must happen after the widget unmount traversal. A held
    // public subscription keeps the controller alive, unless its scope closes.
    scheduleMicrotask(() {
      if (subscription == null || subscription.closed) return;
      try {
        if (owned != null && subscription.read().confirmationAction == owned) {
          controller?.cancelConfirmation();
        }
      } finally {
        subscription.close();
      }
    });
    super.dispose();
  }

  Widget tile(SessionPowerState state, SessionPowerAction action) {
    final look = SidebarLook.of(context);
    final label = powerActionLabel(action);
    final available = state.availabilityFor(action);
    return Expanded(
      child: Pressable(
        label: available.unavailableReason == null
            ? label
            : '$label. ${available.unavailableReason}',
        onTap: !state.busy && available.enabled ? () => request(action) : null,
        autofocus: action == SessionPowerAction.lock,
        radius: 24,
        focusedRadius: 40,
        color: look.block,
        focusedColor: look.accent,
        focusedForeground: look.onAccent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 96),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_icon(action), size: 30),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sessionPowerProvider);
    final controller = ref.read(sessionPowerProvider.notifier);
    final action = state.confirmationAction;
    final owns = action != null && action == _owned;
    final quiet = TextStyle(
      fontSize: 14,
      color: SidebarLook.of(context).colors.onSurfaceVariant,
    );
    final errors = [
      if (_error != null) Text(_error!, style: quiet),
      if (state.error != null) Text(state.error!, style: quiet),
    ];
    if (action != null) {
      final label = powerActionLabel(action);
      return ScreenFrame(
        key: const ValueKey('confirm'),
        title: '$label?',
        actions: [
          PillButton(
            'Cancel',
            state.busy
                ? null
                : owns
                ? controller.cancelConfirmation
                : widget.onDone,
            autofocus: true,
          ),
          PillButton(
            label,
            !state.busy && owns ? confirm : null,
            kind: PillKind.danger,
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Open apps will close. Unsaved work may be lost.',
              style: quiet,
            ),
            if (!owns)
              Text(
                'Another panel requested this action. Complete it there.',
                style: quiet,
              ),
            ...errors,
          ],
        ),
      );
    }
    const rows = [
      [
        SessionPowerAction.lock,
        SessionPowerAction.suspend,
        SessionPowerAction.hibernate,
      ],
      [
        SessionPowerAction.logout,
        SessionPowerAction.reboot,
        SessionPowerAction.powerOff,
      ],
    ];
    final restart = state.availabilityFor(SessionPowerAction.restartDenial);
    return ScreenFrame(
      key: const ValueKey('actions'),
      title: 'Power',
      leading: PillButton(
        powerActionLabel(SessionPowerAction.restartDenial),
        !state.busy && restart.enabled
            ? () => request(SessionPowerAction.restartDenial)
            : null,
        icon: _icon(SessionPowerAction.restartDenial),
      ),
      actions: [PillButton('Cancel', widget.onDone)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final row in rows)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [for (final action in row) tile(state, action)],
              ),
            ),
          for (final action in [
            ...rows.expand((r) => r),
            SessionPowerAction.restartDenial,
          ])
            if (state.availabilityFor(action).unavailableReason
                case final reason?)
              Text(
                '${powerActionLabel(action)} is not available: '
                '${reason[0].toLowerCase()}${reason.substring(1)}.',
                style: quiet.copyWith(fontSize: 12),
              ),
          ...errors,
        ],
      ),
    );
  }
}
