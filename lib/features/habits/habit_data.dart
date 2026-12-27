import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../ui/ui.dart' show full;

/// The days on which a habit was done. A tick changes this for its own habit
/// only, so nothing else is drawn again.
final doneDaysProvider = Provider.autoDispose.family<Set<Day>, String>(
  (ref, habitId) => ref
      .watch(_doneProvider.select((all) => all[habitId] ?? const _Days({})))
      .days,
);

final _doneProvider = Provider<Map<String, _Days>>((ref) {
  final all = <String, Set<Day>>{};
  for (final check in ref.watch(habitChecksProvider)) {
    if (check.done) (all[check.habitId] ??= {}).add(check.day);
  }
  return all.map((id, days) => MapEntry(id, _Days(days)));
});

/// Equal to another one with the same days, for `select`.
@immutable
class _Days {
  const _Days(this.days);

  final Set<Day> days;

  @override
  bool operator ==(Object other) =>
      other is _Days && setEquals(other.days, days);

  @override
  int get hashCode => days.length;
}

/// Ticks or unticks a day, which must not be after [today]. [dayText] names it
/// in the history.
void tickHabit(
  Repos repos,
  Habit habit,
  Day day, {
  required bool done,
  required Day today,
  required String dayText,
}) {
  if (day.compareTo(today) > 0) return;
  repos
      .of(RecordTypes.habitCheck)
      .save(
        HabitCheck(habitId: habit.id, day: day, done: done),
        message: '${done ? 'Ticked' : 'Unticked'} "${habit.name}" for $dayText',
      );
}

void addHabit(Repos repos, String name) {
  final habits = repos.of(RecordTypes.habit).all();
  repos
      .of(RecordTypes.habit)
      .save(
        Habit(
          id: '',
          name: name,
          order: habits.isEmpty ? 0 : habits.last.order + 1,
        ),
        message: 'Added the habit "$name"',
      );
}

/// Puts a habit at place [to] of the list.
void moveHabit(Repos repos, String id, int to) {
  final habits = [...repos.of(RecordTypes.habit).all()];
  final from = habits.indexWhere((habit) => habit.id == id);
  if (from < 0 || from == to || to < 0 || to >= habits.length) return;
  final habit = habits.removeAt(from);
  habits.insert(to, habit);
  repos.commit('Moved the habit "${habit.name}"', (batch) {
    for (final (order, habit) in habits.indexed) {
      batch.save(habit.copyWith(order: order), base: habit);
    }
  });
}

/// Deletes a habit with all its ticks, and returns those for [restoreHabit].
List<HabitCheck> deleteHabit(Repos repos, Habit habit) {
  final checks = [
    for (final check in repos.of(RecordTypes.habitCheck).all())
      if (check.habitId == habit.id) check,
  ];
  repos.commit('Deleted the habit "${habit.name}"', (batch) {
    batch.delete(habit);
    checks.forEach(batch.delete);
  });
  return checks;
}

/// Leaves alone what came back meanwhile, such as through another device.
void restoreHabit(Repos repos, Habit habit, List<HabitCheck> checks) =>
    repos.commit('Restored the habit "${habit.name}"', (batch) {
      if (repos.of(RecordTypes.habit).get(habit.id) == null) batch.save(habit);
      for (final check in checks) {
        if (repos.of(RecordTypes.habitCheck).get(check.id) == null) {
          batch.save(check);
        }
      }
    });

String days(int count) => count == 1 ? '1 day' : '${full(count)} days';
