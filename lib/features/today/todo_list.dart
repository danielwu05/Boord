import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../review/queue.dart';

/// Something to do today.
sealed class TodoItem {
  const TodoItem();

  /// The same on every day and after a restart.
  String get id;
  int get minutes;
  bool get done => false;
}

/// All flashcards that are due.
final class CardsTodo extends TodoItem {
  const CardsTodo(this.count, this.minutes);

  final int count;
  @override
  final int minutes;
  @override
  String get id => 'cards';
}

final class TopicTodo extends TodoItem {
  const TopicTodo(this.topic, this.method, this.minutes);

  final Topic topic;
  final ReviewMethod method;
  @override
  final int minutes;
  @override
  String get id => 'topic:${topic.id}';
}

final class TaskTodo extends TodoItem {
  const TaskTodo(this.task);

  final Task task;
  @override
  String get id => 'task:${task.id}';
  @override
  int get minutes => task.minutes;
  @override
  bool get done => task.doneAt != null;
}

/// All habits that are not ticked yet.
final class HabitsTodo extends TodoItem {
  const HabitsTodo(this.count);

  final int count;
  @override
  int get minutes => count * 5;
  @override
  String get id => 'habits';
}

/// What is to do on [today]: reviews, then the tasks that are due or late, then
/// the habits. Tasks that were finished today stay on the list.
List<TodoItem> todoItems({
  required Day today,
  required List<Task> tasks,
  required ReviewQueue? queue,
  required List<Topic> topics,
  required int habitsLeft,
}) {
  int whole(double minutes) => minutes <= 1 ? 1 : (minutes - 1e-6).ceil();
  final cards = queue?.dueCards ?? const [];
  final byId = {for (final topic in topics) topic.id: topic};
  return [
    if (cards.isNotEmpty)
      CardsTodo(
        cards.length,
        whole(cards.fold(0, (sum, card) => sum + card.minutes)),
      ),
    for (final item in queue?.dueTopics ?? const <QueueItem>[])
      if (byId[item.itemId] case final topic?)
        TopicTodo(topic, item.method, whole(item.minutes)),
    for (final task in tasks)
      if (task.due case final due?
          when due.compareTo(today) <= 0 &&
              (task.doneAt == null || Day.of(task.doneAt!) == today))
        TaskTodo(task),
    if (habitsLeft > 0) HabitsTodo(habitsLeft),
  ];
}

/// How many habits are not ticked today.
final habitsLeftProvider = Provider.autoDispose<int>((ref) {
  final today = ref.watch(todayProvider);
  final ticked = {
    for (final check in ref.watch(habitChecksProvider))
      if (check.done && check.day == today) check.habitId,
  };
  return ref
      .watch(habitsProvider)
      .where((habit) => !ticked.contains(habit.id))
      .length;
});

/// What fits in the time the user has.
class FittedTodo {
  const FittedTodo._(this.shown, this.left, this.minutes);

  /// Takes [items] in order, as long as they fit in [budget] minutes; null
  /// means all of them. Smaller ones fill what a larger one leaves. Finished
  /// ones take no time.
  factory FittedTodo(List<TodoItem> items, int? budget) {
    var minutes = 0, left = 0;
    final shown = <TodoItem>[];
    for (final item in items) {
      if (item.done) {
        shown.add(item);
      } else if (budget == null || minutes + item.minutes <= budget) {
        minutes += item.minutes;
        shown.add(item);
      } else {
        left++;
      }
    }
    return FittedTodo._(shown, left, minutes);
  }

  final List<TodoItem> shown;

  /// How many do not fit.
  final int left;

  /// What the open items of [shown] take.
  final int minutes;
}

/// Today's reviews, or null until the first frame was drawn, since building
/// the queue takes a moment and Today has to open at once.
final queueOnTodayProvider = Provider<ReviewQueue?>(
  (ref) => ref.watch(_drawnProvider) ? ref.watch(reviewQueueProvider) : null,
);

final _drawnProvider = NotifierProvider<_Drawn, bool>(_Drawn.new);

class _Drawn extends Notifier<bool> {
  @override
  bool build() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (ref.mounted) state = true;
      })
      ..ensureVisualUpdate();
    return false;
  }
}

// What follows belongs to one device and one day, so it is no part of the
// user's data: it goes in the store's device values, not in a commit.

/// Ids of the items put off until tomorrow. Their due dates do not change.
final notTodayProvider = NotifierProvider<NotToday, Set<String>>(NotToday.new);

class NotToday extends Notifier<Set<String>> {
  static const deviceKey = 'today.later';

  @override
  Set<String> build() {
    // Read again each day: what is stored only counts on its own day.
    final today = ref.watch(todayProvider);
    try {
      if (jsonDecode(ref.watch(storeProvider).deviceValue(deviceKey) ?? '{}')
          case {'day': final String day, 'ids': final List<Object?> ids}
          when day == today.key) {
        return ids.whereType<String>().toSet();
      }
    } on FormatException {
      // Damaged, so nothing is put off.
    }
    return const {};
  }

  void putOff(String id) => _store({...state, id});

  void bringBack() => _store(const {});

  void _store(Set<String> ids) {
    final today = ref.read(todayProvider);
    ref
        .read(storeProvider)
        .setDeviceValue(
          deviceKey,
          ids.isEmpty
              ? null
              : jsonEncode({'day': today.key, 'ids': ids.toList()}),
        );
    state = ids;
  }
}

/// The minutes the user has for today's list; null means as long as it takes.
final timeBudgetProvider = NotifierProvider<TimeBudget, int?>(TimeBudget.new);

class TimeBudget extends Notifier<int?> {
  static const deviceKey = 'today.budget';
  static const options = [
    (30, '30 min'),
    (60, '1 h'),
    (120, '2 h'),
    (null, 'All of it'),
  ];

  @override
  int? build() {
    final stored = int.tryParse(
      ref.watch(storeProvider).deviceValue(deviceKey) ?? '',
    );
    return options.any((option) => option.$1 == stored) ? stored : null;
  }

  void choose(int? minutes) {
    ref.read(storeProvider).setDeviceValue(deviceKey, minutes?.toString());
    state = minutes;
  }
}

/// Ticks a task off, or opens it again.
void setTaskDone(WidgetRef ref, Task task, bool done) {
  final repo = ref.read(taskRepoProvider);
  final now = repo.get(task.id);
  if (now == null) return;
  repo.save(
    now.copyWith(doneAt: done ? ref.read(clockProvider).now() : null),
    base: now,
    message: '${done ? 'Finished' : 'Reopened'} the task "${now.title}"',
  );
}
