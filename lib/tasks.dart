// SPDX-License-Identifier: GPL-3.0-only
/// What the footer keeps: tasks, saved with the plugin's options, and a timer
/// that lives as long as the shell.
library;

import 'dart:convert';

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The time of day, replaced in tests.
final wallClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

@immutable
class Task {
  const Task(this.text, {this.done = false});
  final String text;
  final bool done;

  @override
  bool operator ==(Object other) =>
      other is Task && other.text == text && other.done == done;
  @override
  int get hashCode => Object.hash(text, done);
}

const tasksOption = TextOption('licorice_nook_bar.tasks');

/// Leaves out what it cannot read. The file is the user's to edit.
List<Task> parseTasks(String saved) {
  if (saved.isEmpty) return const [];
  try {
    final list = jsonDecode(saved);
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item case {'text': final String text} when text.isNotEmpty)
          Task(text, done: item['done'] == true),
    ];
  } on FormatException {
    return const [];
  }
}

String encodeTasks(List<Task> tasks) => tasks.isEmpty
    ? ''
    : jsonEncode([
        for (final task in tasks)
          {'text': task.text, if (task.done) 'done': true},
      ]);

List<Task> watchTasks(WidgetRef ref) => parseTasks(tasksOption.watch(ref));

/// Changes the tasks as they are saved now, not as a widget last saw them.
void changeTasks(WidgetRef ref, void Function(List<Task> tasks) change) {
  final tasks = [
    ...parseTasks(tasksOption.read(ref.read(shellSettingsProvider))),
  ];
  change(tasks);
  tasksOption.save(ref, encodeTasks(tasks));
}

enum TimerKind {
  focus(Duration(minutes: 25), 'Focus'),
  rest(Duration(minutes: 5), 'Break'),
  stopwatch(null, 'Stopwatch');

  const TimerKind(this.length, this.label);

  /// Null when it counts up.
  final Duration? length;
  final String label;
}

/// Nothing here ticks: the time is worked out from when it was started.
@immutable
class TimerRun {
  const TimerRun({this.before = Duration.zero, this.since});

  /// Counted before the last start.
  final Duration before;

  /// Null while it is paused.
  final DateTime? since;

  Duration elapsed(DateTime now) {
    final since = this.since;
    if (since == null) return before;
    final more = now.difference(since);
    return more.isNegative ? before : before + more;
  }
}

@immutable
class FooterTimer {
  const FooterTimer({this.kind = TimerKind.focus, this.runs = const {}});
  final TimerKind kind;
  final Map<TimerKind, TimerRun> runs;
  TimerRun get run => runs[kind] ?? const TimerRun();
}

class FooterTimerController extends Notifier<FooterTimer> {
  @override
  FooterTimer build() => const FooterTimer();

  DateTime get now => ref.read(wallClockProvider)();

  void show(TimerKind kind) =>
      state = FooterTimer(kind: kind, runs: state.runs);

  void _set(TimerRun run) => state = FooterTimer(
    kind: state.kind,
    runs: {...state.runs, state.kind: run},
  );

  void start() {
    if (state.run.since == null) {
      _set(TimerRun(before: state.run.before, since: now));
    }
  }

  void pause() => _set(TimerRun(before: state.run.elapsed(now)));
  void reset() => _set(const TimerRun());
}

final footerTimerProvider =
    NotifierProvider<FooterTimerController, FooterTimer>(
      FooterTimerController.new,
    );
