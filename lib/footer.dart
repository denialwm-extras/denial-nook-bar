// SPDX-License-Identifier: GPL-3.0-only
/// The last card: the date and the tasks, and behind it a calendar, a task
/// list and a timer.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'look.dart';
import 'smooth.dart';
import 'tasks.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String dateLabel(DateTime day) =>
    '${_days[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}';

String footerLabel(DateTime day, int open) => switch (open) {
  0 => dateLabel(day),
  1 => '${dateLabel(day)} • 1 task',
  _ => '${dateLabel(day)} • $open tasks',
};

/// The first day of the week where the user lives, as [DateTime.weekday].
int firstWeekday(Locale locale) {
  final country = locale.countryCode ?? '';
  return _sunday.contains(country)
      ? DateTime.sunday
      : _saturday.contains(country)
      ? DateTime.saturday
      : DateTime.monday;
}

const _sunday = {
  ...{'BR', 'CA', 'CO', 'DO', 'GT', 'HK', 'HN', 'ID', 'IL', 'IN', 'JM', 'JP'},
  ...{'KE', 'KR', 'MX', 'NI', 'PA', 'PE', 'PH', 'PK', 'PR', 'PT', 'PY', 'SA'},
  ...{'SG', 'SV', 'TH', 'TW', 'US', 'VE', 'ZA', 'ZW'},
};
const _saturday = {
  ...{'AE', 'AF', 'BH', 'DZ', 'EG', 'IQ', 'IR', 'JO', 'KW', 'LY', 'OM', 'QA'},
  ...{'SD', 'SY'},
};

/// Six weeks that hold the month of [month].
List<DateTime> calendarDays(DateTime month, int firstWeekday) {
  final first = DateTime(month.year, month.month);
  final before = (first.weekday - firstWeekday) % 7;
  return [
    for (var i = 0; i < 42; i++)
      DateTime(first.year, first.month, 1 - before + i),
  ];
}

class SidebarFooter extends ConsumerStatefulWidget {
  const SidebarFooter({
    super.key,
    required this.open,
    required this.onToggle,
    required this.rowHeight,
    required this.openHeight,
  });
  final bool open;
  final VoidCallback onToggle;
  final double rowHeight, openHeight;
  @override
  ConsumerState<SidebarFooter> createState() => _SidebarFooterState();
}

class _SidebarFooterState extends ConsumerState<SidebarFooter> {
  int tab = 0;
  Timer? minute;

  @override
  void initState() {
    super.initState();
    nextMinute();
  }

  /// The date can change while the panel stays open.
  void nextMinute() {
    final now = ref.read(wallClockProvider)();
    minute = Timer(Duration(seconds: max(1, 60 - now.second)), () {
      if (!DateUtils.isSameDay(now, ref.read(wallClockProvider)())) {
        setState(() {});
      }
      nextMinute();
    });
  }

  @override
  void dispose() {
    minute?.cancel();
    super.dispose();
  }

  void turn(int by) => setState(() => tab = (tab + by) % 3);

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final now = ref.watch(wallClockProvider)();
    final open = watchTasks(ref).where((t) => !t.done).length;
    if (!widget.open) {
      final label = footerLabel(now, open);
      return SidebarCard(
        padding: EdgeInsets.zero,
        child: Pressable(
          label: '$label. Open calendar, tasks and timer',
          onTap: widget.onToggle,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: widget.rowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: SmoothBox(
                        color: look.block,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.keyboard_arrow_up, size: 20),
                    ),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageDown, control: true): () =>
            turn(1),
        const SingleActivator(LogicalKeyboardKey.pageUp, control: true): () =>
            turn(-1),
      },
      child: SidebarCard(
        padding: EdgeInsets.zero,
        // The card grows over content that already has its final height.
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: widget.openHeight,
            maxHeight: widget.openHeight,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 72,
                    child: SingleChildScrollView(
                      child: Column(
                        spacing: 6,
                        children: [
                          RoundButton(
                            Icons.keyboard_arrow_down,
                            'Close calendar, tasks and timer',
                            widget.onToggle,
                            size: 32,
                            color: look.block,
                            autofocus: keyboardNavigation.value,
                          ),
                          for (final (i, (icon, label)) in const [
                            (Icons.calendar_month, 'Calendar'),
                            (Icons.task_alt, 'Tasks'),
                            (Icons.timer_outlined, 'Timer'),
                          ].indexed)
                            _Tab(
                              icon,
                              label,
                              selected: tab == i,
                              onTap: () => setState(() => tab = i),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: switch (tab) {
                      0 => _Calendar(today: DateUtils.dateOnly(now)),
                      1 => const _Tasks(),
                      _ => const _TimerView(),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab(
    this.icon,
    this.label, {
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Pressable(
      label: label,
      selected: selected,
      onTap: onTap,
      radius: 14,
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Container(
              width: 48,
              height: 28,
              decoration: SmoothBox(
                color: selected ? look.colors.secondaryContainer : null,
                borderRadius: look.radius(14),
              ),
              child: Icon(
                icon,
                size: 20,
                color: selected ? look.colors.onSecondaryContainer : null,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _Calendar extends StatefulWidget {
  const _Calendar({required this.today});
  final DateTime today;
  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  int offset = 0;

  void move(int by) => setState(() => offset += by);

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final today = widget.today;
    final month = DateTime(today.year, today.month + offset);
    final start = firstWeekday(
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    final days = calendarDays(month, start);
    Widget cell(String text, {bool heading = false, DateTime? day}) {
      final now = day == today;
      final other = day != null && day.month != month.month;
      return Expanded(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 34),
            alignment: Alignment.center,
            decoration: SmoothBox(
              color: now ? look.accent : null,
              borderRadius: look.radius(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                semanticsLabel: day == null
                    ? null
                    : '${dateLabel(day)}${now ? ', today' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: now || heading ? FontWeight.w500 : null,
                  color: now
                      ? look.onAccent
                      : other || heading
                      ? look.colors.onSurfaceVariant
                      : look.colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Pressable(
                  label:
                      '${_months[month.month - 1]} ${month.year}'
                      '${offset == 0 ? '' : ', go to today'}',
                  tooltip: offset == 0 ? null : 'Go to today',
                  onTap: () => setState(() => offset = 0),
                  radius: 14,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 30),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              '${_months[month.month - 1]} ${month.year}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            RoundButton(
              Icons.chevron_left,
              'Previous month',
              () => move(-1),
              size: 30,
              color: look.block,
            ),
            RoundButton(
              Icons.chevron_right,
              'Next month',
              () => move(1),
              size: 30,
              color: look.block,
            ),
          ],
        ),
        const SizedBox(height: 2),
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                cell(_days[(start - 1 + i) % 7].substring(0, 2), heading: true),
            ],
          ),
        ),
        for (var week = 0; week < 6; week++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final day in days.skip(week * 7).take(7))
                  cell('${day.day}', day: day),
              ],
            ),
          ),
      ],
    );
  }
}

class _Tasks extends ConsumerStatefulWidget {
  const _Tasks();
  @override
  ConsumerState<_Tasks> createState() => _TasksState();
}

class _TasksState extends ConsumerState<_Tasks> {
  bool done = false, adding = false;
  final text = TextEditingController();

  /// The deleted task and where it was, while it can come back.
  ({Task task, int index})? deleted;
  Timer? forget;

  @override
  void dispose() {
    forget?.cancel();
    text.dispose();
    super.dispose();
  }

  void delete(int index, Task task) {
    changeTasks(ref, (tasks) {
      if (index < tasks.length && tasks[index] == task) tasks.removeAt(index);
    });
    forget?.cancel();
    forget = Timer(
      const Duration(seconds: 5),
      () => setState(() => deleted = null),
    );
    setState(() => deleted = (task: task, index: index));
  }

  void undo() {
    final last = deleted;
    if (last == null) return;
    forget?.cancel();
    changeTasks(
      ref,
      (tasks) => tasks.insert(min(last.index, tasks.length), last.task),
    );
    setState(() => deleted = null);
  }

  void add() {
    final value = text.text.trim();
    if (value.isNotEmpty) {
      changeTasks(ref, (tasks) => tasks.add(Task(value)));
    }
    text.clear();
    setState(() => adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final shown = [
      for (final (i, task) in watchTasks(ref).indexed)
        if (task.done == done) (i, task),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedTabs(
          labels: const ['To do', 'Done'],
          selected: done ? 1 : 0,
          onSelected: (i) => setState(() => done = i == 1),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(
                    done ? 'Nothing done yet' : 'No tasks',
                    style: TextStyle(
                      fontSize: 13,
                      color: look.colors.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final (i, task) in shown)
                      ScreenRow(
                        key: ValueKey((i, task.text)),
                        icon: Icon(
                          task.done
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 20,
                        ),
                        label: task.text,
                        detail: null,
                        onTap: () => changeTasks(ref, (tasks) {
                          if (i < tasks.length && tasks[i] == task) {
                            tasks[i] = Task(task.text, done: !task.done);
                          }
                        }),
                        trailing: RoundButton(
                          Icons.delete_outline,
                          'Delete ${task.text}',
                          () => delete(i, task),
                          size: 32,
                          iconSize: 18,
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 6),
        if (adding)
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () {
                text.clear();
                setState(() => adding = false);
              },
            },
            child: LineInput(
              label: 'Task',
              controller: text,
              autofocus: true,
              onSubmitted: (_) => add(),
              trailing: RoundButton(Icons.check, 'Save task', add, size: 32),
            ),
          )
        else
          Row(
            children: [
              if (deleted != null)
                Flexible(
                  child: PillButton(
                    'Undo',
                    undo,
                    tooltip: 'Bring the task back',
                  ),
                ),
              const Spacer(),
              PillButton(
                'Add task',
                () => setState(() {
                  adding = true;
                  done = false;
                }),
                icon: Icons.add,
                kind: PillKind.filled,
              ),
            ],
          ),
      ],
    );
  }
}

/// Minutes and seconds, with hours only when there are any.
String timerLabel(Duration time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final rest = '${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  return time.inHours > 0 ? '${time.inHours}:$rest' : rest;
}

class _TimerView extends ConsumerStatefulWidget {
  const _TimerView();
  @override
  ConsumerState<_TimerView> createState() => _TimerViewState();
}

class _TimerViewState extends ConsumerState<_TimerView> {
  Timer? tick;

  /// Every second that the dial has to show, and only the dial.
  final second = ValueNotifier(0);

  @override
  void dispose() {
    tick?.cancel();
    second.dispose();
    super.dispose();
  }

  ({Duration elapsed, bool begun, bool over, bool running}) read() {
    final state = ref.read(footerTimerProvider);
    final elapsed = state.run.elapsed(ref.read(wallClockProvider)());
    final length = state.kind.length;
    final over = length != null && elapsed >= length;
    return (
      elapsed: elapsed,
      begun: elapsed > Duration.zero,
      over: over,
      running: state.run.since != null && !over,
    );
  }

  /// To the next whole second, only while there is one to show.
  void wait() {
    tick?.cancel();
    final now = read();
    tick = !now.running
        ? null
        : Timer(
            Duration(milliseconds: 1000 - now.elapsed.inMilliseconds % 1000),
            () {
              final next = read();
              if (next.begun != now.begun || next.over != now.over) {
                setState(() {});
              } else {
                second.value++;
                wait();
              }
            },
          );
  }

  @override
  Widget build(BuildContext context) {
    final kind = ref.watch(footerTimerProvider).kind;
    final control = ref.read(footerTimerProvider.notifier);
    final (elapsed: _, :begun, :over, :running) = read();
    wait();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedTabs(
          labels: [for (final kind in TimerKind.values) kind.label],
          selected: kind.index,
          onSelected: (i) => control.show(TimerKind.values[i]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: ListenableBuilder(
                listenable: second,
                builder: (context, _) => _dial(context, kind),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            if (!over)
              PillButton(
                running
                    ? 'Pause'
                    : begun
                    ? 'Resume'
                    : 'Start',
                running ? control.pause : control.start,
                kind: PillKind.filled,
                height: 32,
              ),
            PillButton('Reset', begun ? control.reset : null, height: 32),
          ],
        ),
      ],
    );
  }

  Widget _dial(BuildContext context, TimerKind kind) {
    final look = SidebarLook.of(context);
    final (:elapsed, begun: _, :over, running: _) = read();
    final length = kind.length;
    // Counting down, a second that has begun still shows.
    final shown = length == null
        ? elapsed
        : over
        ? Duration.zero
        : Duration(seconds: ((length - elapsed).inMilliseconds / 1000).ceil());
    return CustomPaint(
      painter: _Ring(
        length == null
            ? (elapsed.inSeconds % 60) / 60
            : shown.inSeconds / length.inSeconds,
        look.accent,
        look.colors.secondaryContainer,
        look.pixel,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                timerLabel(shown),
                style: const TextStyle(
                  fontSize: 26,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                over ? 'Time is up' : kind.label,
                style: TextStyle(
                  fontSize: 12,
                  color: look.colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.share, this.color, this.track, this.pixel);
  final double share;
  final Color color, track;
  final double pixel;
  @override
  void paint(Canvas canvas, Size size) {
    void line(double turns, Color color) => paintSmoothArc(
      canvas,
      size.center(Offset.zero),
      size.shortestSide / 2 - 4,
      2 * pi * turns.clamp(0, 1),
      8,
      color,
      pixel,
    );
    line(1, track);
    line(share, color);
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.pixel != pixel;
}
