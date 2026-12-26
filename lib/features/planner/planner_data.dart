import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';

bool isOverdue(Task task, Day today) =>
    task.doneAt == null && task.due != null && task.due!.compareTo(today) < 0;

/// Open tasks by due day, those without one last, then done ones, newest first.
/// [tasks] come in the order of `tasksProvider`.
List<Task> inPlannerOrder(Iterable<Task> tasks) => [
  for (final task in tasks)
    if (task.doneAt == null) task,
  ...[
    for (final task in tasks)
      if (task.doneAt != null) task,
  ]..sort((a, b) => b.doneAt!.compareTo(a.doneAt!)),
];

/// What is planned for a day: open tasks that are due by then or at no given
/// time, and those done on that day.
List<Task> tasksForDay(Iterable<Task> tasks, Day day) => inPlannerOrder([
  for (final task in tasks)
    if (switch (task.doneAt) {
      final done? => Day.of(done) == day,
      null => task.due == null || task.due!.compareTo(day) <= 0,
    })
      task,
]);

/// How many tasks each goal has, and how many of them are done, by goal id.
final goalTasksProvider = Provider<Map<String, ({int done, int all})>>((ref) {
  final counts = <String, ({int done, int all})>{};
  for (final task in ref.watch(tasksProvider)) {
    final goal = task.goalId;
    if (goal == null) continue;
    final (:done, :all) = counts[goal] ?? (done: 0, all: 0);
    counts[goal] = (done: done + (task.doneAt == null ? 0 : 1), all: all + 1);
  }
  return counts;
});

/// `45 min`, `2 h` or `1 h 30 min`.
String minutesText(int minutes) {
  final hours = minutes ~/ 60, rest = minutes % 60;
  return [
    if (hours > 0) '$hours h',
    if (rest > 0 || hours == 0) '$rest min',
  ].join(' ');
}

/// `Today`, `Tomorrow`, or the date, with the year when it is another one.
String dayText(Day day, DateOrder order, Day today) =>
    switch (day.diff(today)) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ =>
        day.year == today.year
            ? formatShortDay(day, order)
            : '${formatShortDay(day, order)} ${day.year}',
    };

String taskName(Task task) =>
    task.title.isEmpty ? 'Task without a title' : task.title;

String goalName(Goal goal) =>
    goal.title.isEmpty ? 'Goal without a title' : goal.title;
