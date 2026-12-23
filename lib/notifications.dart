// SPDX-License-Identifier: GPL-3.0-only
/// The notifications: a card on the first page and a screen of their own.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart' show ShellServices;
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'dashboard_offer.dart';
import 'look.dart';
import 'smooth.dart';
import 'tasks.dart' show wallClockProvider;

/// How far a drag must have gone when it ends, to dismiss.
const dismissDistance = 70.0;

/// How far one that the app keeps gives way.
const pinnedDistance = 24.0;

String countLabel(int count) => switch (count) {
  0 => 'No notifications',
  1 => '1 notification',
  _ => '$count notifications',
};

String ageLabel(int timeMs, DateTime now) {
  if (timeMs <= 0) return '';
  final age = now.difference(DateTime.fromMillisecondsSinceEpoch(timeMs));
  if (age.inMinutes < 1) return 'now';
  if (age.inHours < 1) return '${age.inMinutes}m';
  if (age.inDays < 1) return '${age.inHours}h';
  return '${age.inDays}d';
}

/// Silence, how many there are, and Clear all. It never scrolls away.
class NotificationSummary extends ConsumerWidget {
  const NotificationSummary({super.key, this.onOpen});

  /// Opens the screen, where the list has no room on the page.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SidebarLook.of(context);
    final state = ref.watch(desktopNotificationsProvider);
    final control = ref.read(desktopNotificationsProvider.notifier);
    final count = state.history.length;
    final silent = state.doNotDisturb;
    final open = count == 0 ? null : onOpen;
    final text = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            countLabel(count),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        if (open != null) const Icon(Icons.chevron_right, size: 18),
      ],
    );
    return Row(
      spacing: 6,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 48,
          child: Pressable(
            label: 'Silence notifications',
            tooltip: silent ? 'Notifications are silent' : 'Silence',
            toggled: silent,
            onTap: control.toggleDoNotDisturb,
            color: silent ? look.accent : look.block,
            foreground: silent ? look.onAccent : null,
            child: const Center(
              child: Icon(Icons.notifications_paused_outlined, size: 20),
            ),
          ),
        ),
        Expanded(
          child: open == null
              ? DecoratedBox(
                  decoration: SmoothBox(
                    color: look.block,
                    borderRadius: look.radius(17),
                  ),
                  child: text,
                )
              : Pressable(
                  label: '${countLabel(count)}, show them',
                  onTap: open,
                  color: look.block,
                  child: text,
                ),
        ),
        SizedBox(
          width: 48,
          child: Pressable(
            label: 'Clear all',
            tooltip: 'Clear all',
            onTap: state.groups.any((g) => g.clearable)
                ? control.clearAll
                : null,
            color: look.block,
            child: const Center(child: Icon(Icons.clear_all, size: 20)),
          ),
        ),
      ],
    );
  }
}

/// The groups, newest first. One can be dragged away to either side.
class NotificationList extends ConsumerStatefulWidget {
  const NotificationList({
    super.key,
    required this.services,
    required this.onNotice,
    this.shrinkWrap = false,
  });
  final ShellServices services;
  final ValueChanged<String> onNotice;
  final bool shrinkWrap;
  @override
  ConsumerState<NotificationList> createState() => _NotificationListState();
}

typedef _Drag = ({String key, double dx});

class _NotificationListState extends ConsumerState<NotificationList>
    with SingleTickerProviderStateMixin {
  /// What is being dragged or is on its way back.
  final drag = ValueNotifier<_Drag?>(null);
  late final back = AnimationController(vsync: this)..addListener(follow);
  double from = 0;
  final expanded = <String>{};
  final leaving = <String>{};
  final departing = <String, DesktopNotificationGroup>{};
  final pending = <String, VoidCallback>{};
  bool closing = false;
  final nodes = <String, FocusNode>{};
  List<String> order = const [];

  void follow() {
    final now = drag.value;
    if (now == null) return;
    final t = const Cubic(0.42, 1.67, 0.21, 0.90).transform(back.value);
    drag.value = back.isCompleted ? null : (key: now.key, dx: from * (1 - t));
  }

  @override
  void dispose() {
    closing = true;
    for (final send in pending.values.toList()) {
      scheduleMicrotask(send);
    }
    pending.clear();
    back.dispose();
    drag.dispose();
    for (final node in nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void letGo() {
    final now = drag.value;
    if (now == null) return;
    if (liquidMotionReducedOf(context)) {
      drag.value = null;
      return;
    }
    from = now.dx;
    back
      ..duration = motion(context, 350)
      ..forward(from: 0);
  }

  void move(DesktopNotificationGroup group, double dx) {
    back.stop();
    final limit = group.clearable ? double.infinity : pinnedDistance;
    drag.value = (key: group.key, dx: dx.clamp(-limit, limit));
  }

  void end(DesktopNotificationGroup group) {
    if (!ref
        .read(desktopNotificationsProvider)
        .groups
        .any((g) => g.key == group.key)) {
      letGo();
      return;
    }
    final dx = drag.value?.dx ?? 0;
    if (group.clearable && dx.abs() > dismissDistance) {
      dismiss(group);
    }
    letGo();
  }

  void dismiss(DesktopNotificationGroup group) {
    if (!group.clearable || leaving.contains(group.key)) return;
    final node = nodes[group.key];
    if (node?.hasFocus ?? false) {
      final at = order.indexOf(group.key);
      final next = at + 1 < order.length
          ? order[at + 1]
          : at > 0
          ? order[at - 1]
          : null;
      if (next != null) nodes[next]?.requestFocus();
    }
    // Capture the exact records and controller now. A new notification in the
    // same group must survive, and closing the panel must not lose the request.
    final controller = ref.read(desktopNotificationsProvider.notifier);
    final ids = [
      for (final record in group.records)
        if (record.notification.clearable) record.notification.id,
    ];
    pending[group.key] = () {
      var failed = false;
      for (final id in ids) {
        if (!controller.dismissFromHistory(id)) failed = true;
      }
      if (failed && !closing && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onNotice('Notification could not be dismissed.');
        });
      }
    };
    setState(() {
      leaving.add(group.key);
      departing[group.key] = group;
    });
  }

  /// The row has left. Only now is the service told.
  void gone(String key) {
    if (!mounted) return;
    pending.remove(key)?.call();
    setState(() {
      leaving.remove(key);
      departing.remove(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(
      desktopNotificationsProvider.select((s) => s.groups),
    );
    final groups = [
      for (final group in current) departing[group.key] ?? group,
      for (final group in departing.values)
        if (!current.any((g) => g.key == group.key)) group,
    ];
    if (drag.value case final held?) {
      if (!current.any((g) => g.key == held.key)) {
        back.stop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && drag.value?.key == held.key) drag.value = null;
        });
      }
    }
    order = [for (final group in groups) group.key];
    for (final key in nodes.keys.toList()) {
      if (!order.contains(key)) {
        final node = nodes.remove(key)!;
        WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
      }
    }
    expanded.retainAll(order);
    final now = ref.watch(wallClockProvider)();
    return ListView(
      shrinkWrap: widget.shrinkWrap,
      // Lets the end of the last group come out of the fade.
      padding: EdgeInsets.only(bottom: widget.shrinkWrap ? 0 : 10),
      children: [
        for (final (i, group) in groups.indexed)
          _Leaving(
            key: ValueKey(group.key),
            leaving: leaving.contains(group.key),
            onGone: () => gone(group.key),
            offset: () => drag.value?.key == group.key ? drag.value!.dx : 0,
            child: ValueListenableBuilder(
              valueListenable: drag,
              builder: (context, now, child) {
                final far = now == null
                    ? 9
                    : (order.indexOf(now.key) - i).abs();
                final share = switch (far) {
                  0 => 1.0,
                  1 => 0.3,
                  2 => 0.1,
                  _ => 0.0,
                };
                return Transform.translate(
                  offset: Offset(
                    leaving.contains(group.key) ? 0 : (now?.dx ?? 0) * share,
                    0,
                  ),
                  child: child,
                );
              },
              child: NotificationGroupCard(
                group: group,
                now: now,
                services: widget.services,
                expanded: expanded.contains(group.key),
                focusNode: nodes[group.key] ??= FocusNode(
                  debugLabel: 'Notification',
                ),
                onToggle: () => setState(
                  () => expanded.contains(group.key)
                      ? expanded.remove(group.key)
                      : expanded.add(group.key),
                ),
                onDrag: (dx) => move(group, dx),
                onDragEnd: () => end(group),
                onDragCancel: letGo,
                onDismiss: () => dismiss(group),
                onNotice: widget.onNotice,
              ),
            ),
          ),
      ],
    );
  }
}

/// Slides its child out to the side it was on its way to, then closes the gap.
class _Leaving extends StatefulWidget {
  const _Leaving({
    super.key,
    required this.leaving,
    required this.onGone,
    required this.offset,
    required this.child,
  });
  final bool leaving;
  final VoidCallback onGone;
  final double Function() offset;
  final Widget child;
  @override
  State<_Leaving> createState() => _LeavingState();
}

class _LeavingState extends State<_Leaving>
    with SingleTickerProviderStateMixin {
  late final control = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onGone();
    });
  late final out = CurvedAnimation(
    parent: control,
    curve: const Interval(0, 0.5, curve: Motion.md3EmphasizedAccelerate),
  );
  late final close = ReverseAnimation(
    CurvedAnimation(
      parent: control,
      curve: const Interval(0.5, 1, curve: Motion.md3EmphasizedDecelerate),
    ),
  );
  double from = 0;

  @override
  void didUpdateWidget(_Leaving old) {
    super.didUpdateWidget(old);
    if (widget.leaving == old.leaving) return;
    if (!widget.leaving) {
      control.value = 0;
      return;
    }
    from = widget.offset();
    if (liquidMotionReducedOf(context)) {
      scheduleMicrotask(widget.onGone);
    } else {
      control
        ..duration = motion(context, 600)
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: widget.leaving,
    child: SizeTransition(
      sizeFactor: close,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: LayoutBuilder(
          builder: (context, bounds) => AnimatedBuilder(
            animation: out,
            builder: (context, child) {
              final end = from < 0 ? -bounds.maxWidth : bounds.maxWidth;
              return Transform.translate(
                offset: widget.leaving
                    ? Offset(from + (end - from) * out.value, 0)
                    : Offset.zero,
                child: child,
              );
            },
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

/// Starts after 8 pixels that go more sideways than up or down, for a mouse as
/// for a finger, so that a click with a shaky hand stays a click.
class SidewaysDragRecognizer extends HorizontalDragGestureRecognizer {
  SidewaysDragRecognizer({super.debugOwner});
  final _moved = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _moved[event.pointer] = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _moved[event.pointer] =
          (_moved[event.pointer] ?? Offset.zero) + event.delta;
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _moved.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => _moved.values.any((d) => d.dx.abs() > 8 && d.dx.abs() > d.dy.abs());
}

class NotificationGroupCard extends StatelessWidget {
  const NotificationGroupCard({
    super.key,
    required this.group,
    required this.now,
    required this.services,
    required this.expanded,
    required this.onToggle,
    required this.onDrag,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.onDismiss,
    required this.onNotice,
    this.focusNode,
  });
  final DesktopNotificationGroup group;
  final DateTime now;
  final ShellServices services;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd, onDragCancel, onDismiss;
  final ValueChanged<String> onNotice;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final newest = group.newest.notification;
    final many = group.members.length;
    final single = many < 2;
    final title = single && !expanded && newest.summary.isNotEmpty
        ? newest.summary
        : newest.appName.isEmpty
        ? 'Notification'
        : newest.appName;
    final message = [
      if (!single || newest.summary.isEmpty) newest.summary,
      newest.body,
    ].where((s) => s.isNotEmpty).join(': ').replaceAll('\n', ' ');
    final age = ageLabel(newest.timeMs, now);
    var start = 0.0;
    final head = Row(
      children: [
        NotificationIcon(newest, services: services),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                spacing: 6,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  QuietText(
                    age,
                    style: const TextStyle(fontSize: 12, height: 1.3),
                  ),
                ],
              ),
              if (!expanded && message.isNotEmpty)
                QuietText(
                  message,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 14, height: 1.35),
                ),
              if (!expanded && newest.hasProgress) _Progress(newest.progress),
            ],
          ),
        ),
        if (!group.clearable)
          Tooltip(
            message: 'Kept by the app',
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Icon(
                Icons.push_pin_outlined,
                size: 16,
                color: look.colors.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(width: 4),
        Builder(
          builder: (context) => Container(
            constraints: const BoxConstraints(minHeight: 26, minWidth: 26),
            padding: EdgeInsets.only(left: single ? 4 : 9, right: 4),
            decoration: SmoothBox(
              // Two tints under the pointer would be too light for the number.
              color: litButton(context) ? null : look.item,
              borderRadius: look.radius(13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!single)
                  Text(
                    '$many',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.delete): onDismiss},
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        onDismiss: group.clearable ? onDismiss : null,
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons == kMiddleMouseButton) onDismiss();
          },
          child: RawGestureDetector(
            gestures: {
              SidewaysDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<SidewaysDragRecognizer>(
                    SidewaysDragRecognizer.new,
                    (recognizer) => recognizer
                      ..dragStartBehavior = DragStartBehavior.start
                      ..onStart = ((d) => start = d.globalPosition.dx)
                      ..onUpdate = ((d) => onDrag(d.globalPosition.dx - start))
                      ..onEnd = ((_) => onDragEnd())
                      ..onCancel = onDragCancel,
                  ),
            },
            child: DecoratedBox(
              decoration: SmoothBox(
                color: look.block,
                borderRadius: look.radius(17),
              ),
              child: AnimatedSize(
                duration: motion(context, 350),
                curve: Motion.md3Emphasized,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Pressable(
                      label: [
                        title,
                        if (!single) countLabel(many),
                        if (!expanded) message,
                        age,
                        if (!group.clearable) 'Kept by the app',
                        expanded ? 'Collapse' : 'Expand',
                      ].where((s) => s.isNotEmpty).join(', '),
                      onTap: onToggle,
                      onMenu: onToggle,
                      focusNode: focusNode,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: head,
                      ),
                    ),
                    if (expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Column(
                          spacing: 4,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final record in group.members)
                              _Message(
                                record.notification,
                                now: now,
                                alone: single,
                                onNotice: onNotice,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NotificationIcon extends StatelessWidget {
  const NotificationIcon(
    this.notification, {
    super.key,
    required this.services,
  });
  final DesktopNotification notification;
  final ShellServices services;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final critical =
        notification.urgency == DesktopNotificationUrgency.critical;
    final color = critical
        ? look.colors.onErrorContainer
        : look.colors.onSecondaryContainer;
    final plain = Icon(
      critical ? Icons.priority_high : Icons.chat_bubble_outline,
      size: 20,
      color: color,
    );
    final picture = notification.imagePath;
    final fill = critical
        ? look.colors.errorContainer
        : look.colors.secondaryContainer;
    final radius = look.radius(critical ? 12 : 19);
    if (picture.startsWith('/')) {
      return SmoothClip(
        radius: radius,
        child: ColoredBox(
          color: fill,
          child: Image.file(
            File(picture),
            width: 38,
            height: 38,
            fit: BoxFit.cover,
            cacheWidth: 114,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                SizedBox.square(dimension: 38, child: Center(child: plain)),
          ),
        ),
      );
    }
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: SmoothBox(color: fill, borderRadius: radius),
      child: critical || notification.desktopEntry.isEmpty
          ? plain
          : SizedBox.square(
              dimension: 24,
              child: services.buildApplicationIcon(
                context,
                notification.desktopEntry,
              ),
            ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.percent);
  final int percent;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Container(
      height: 4,
      margin: const EdgeInsets.only(top: 3),
      alignment: Alignment.centerLeft,
      decoration: SmoothBox(
        color: look.colors.secondaryContainer,
        borderRadius: BorderRadius.circular(2),
      ),
      child: FractionallySizedBox(
        widthFactor: percent.clamp(0, 100) / 100,
        child: DecoratedBox(
          decoration: SmoothBox(
            color: look.accent,
            borderRadius: BorderRadius.circular(2),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _Message extends ConsumerStatefulWidget {
  const _Message(
    this.notification, {
    required this.now,
    required this.alone,
    required this.onNotice,
  });
  final DesktopNotification notification;
  final DateTime now;
  final bool alone;
  final ValueChanged<String> onNotice;
  @override
  ConsumerState<_Message> createState() => _MessageState();
}

class _MessageState extends ConsumerState<_Message> {
  bool copied = false;
  Timer? forget;

  @override
  void dispose() {
    forget?.cancel();
    super.dispose();
  }

  Future<void> copy() async {
    final n = widget.notification;
    try {
      await Clipboard.setData(
        ClipboardData(
          text: [n.summary, n.body].where((s) => s.isNotEmpty).join('\n'),
        ),
      );
    } on Object {
      widget.onNotice('The text could not be copied.');
      return;
    }
    if (!mounted) return;
    setState(() => copied = true);
    forget?.cancel();
    forget = Timer(
      const Duration(milliseconds: 1500),
      () => setState(() => copied = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final n = widget.notification;
    final control = ref.read(desktopNotificationsProvider.notifier);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: SmoothBox(color: look.item, borderRadius: look.radius(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (n.summary.isNotEmpty)
            Text(
              widget.alone
                  ? n.summary
                  : [
                      n.summary,
                      ageLabel(n.timeMs, widget.now),
                    ].where((s) => s.isNotEmpty).join(' • '),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          if (n.body.isNotEmpty)
            Text(n.body, style: const TextStyle(fontSize: 13)),
          if (n.hasProgress) _Progress(n.progress),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (n.clearable)
                _Action('Dismiss', Icons.close, () {
                  if (!control.dismissFromHistory(n.id)) {
                    widget.onNotice('Notification could not be dismissed.');
                  }
                }),
              for (final action in n.actions)
                _Action(
                  action.key == 'default' && action.label.isEmpty
                      ? 'Open'
                      : action.label,
                  null,
                  () {
                    if (!control.invokeAction(n.id, action.key)) {
                      widget.onNotice('Notification action unavailable.');
                    }
                  },
                ),
              _Action(
                copied ? 'Copied' : 'Copy',
                copied ? Icons.check : Icons.copy,
                copy,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.icon, this.onTap);
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Pressable(
      label: label,
      onTap: onTap,
      radius: 12,
      color: look.colors.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (icon != null) Icon(icon, size: 16),
              Flexible(
                child: Text(
                  label,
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

/// The card on the first page: the list over the summary, or the summary alone.
class NotificationsCard extends ConsumerWidget {
  const NotificationsCard({
    super.key,
    required this.services,
    required this.list,
    required this.rowHeight,
    required this.onOpen,
    required this.onNotice,
  });
  final ShellServices services;
  final bool list;
  final double rowHeight;
  final VoidCallback onOpen;
  final ValueChanged<String> onNotice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SidebarLook.of(context);
    if (!list) {
      return SidebarCard(
        padding: const EdgeInsets.all(4),
        child: NotificationSummary(onOpen: onOpen),
      );
    }
    final empty = ref.watch(
      desktopNotificationsProvider.select((s) => s.groups.isEmpty),
    );
    // What the list needs to show anything at all.
    final least = MediaQuery.textScalerOf(context).scale(14) * 1.5;
    return SidebarCard(
      child: LayoutBuilder(
        builder: (context, card) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DashboardOffer(
              room: Size(card.maxWidth, card.maxHeight - rowHeight - 6 - least),
            ),
            Expanded(
              child: empty
                  ? LayoutBuilder(
                      builder: (context, bounds) => Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // The icon, its margin and the line of text.
                          if (bounds.maxHeight >=
                              64 +
                                  MediaQuery.textScalerOf(context).scale(14) *
                                      1.5)
                            Container(
                              width: 56,
                              height: 56,
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: SmoothBox(
                                color: look.colors.secondaryContainer,
                                borderRadius: look.radius(17),
                              ),
                              child: Icon(
                                Icons.notifications_active,
                                size: 28,
                                color: look.colors.onSecondaryContainer,
                              ),
                            ),
                          const Text(
                            'Nothing here',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ShaderMask(
                      // The list fades out instead of ending in a cut group.
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [
                          Colors.white,
                          Colors.white,
                          Colors.transparent,
                        ],
                        stops: [0, 1 - 16 / math.max(16, rect.height), 1],
                      ).createShader(rect),
                      child: NotificationList(
                        services: services,
                        onNotice: onNotice,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            SizedBox(height: rowHeight, child: const NotificationSummary()),
          ],
        ),
      ),
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({
    super.key,
    required this.services,
    required this.onDone,
    required this.onNotice,
  });
  final ShellServices services;
  final VoidCallback onDone;
  final ValueChanged<String> onNotice;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(
      desktopNotificationsProvider.select((s) => s.groups),
    );
    return ScreenFrame(
      title: 'Notifications',
      scrolls: groups.isNotEmpty,
      leading: PillButton(
        'Clear all',
        groups.any((g) => g.clearable)
            ? ref.read(desktopNotificationsProvider.notifier).clearAll
            : null,
        icon: Icons.clear_all,
      ),
      actions: [PillButton('Done', onDone, kind: PillKind.filled)],
      child: groups.isEmpty
          ? const ScreenNote('Nothing here')
          : NotificationList(
              services: services,
              onNotice: onNotice,
              shrinkWrap: true,
            ),
    );
  }
}
