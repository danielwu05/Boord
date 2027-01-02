import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/try_write.dart';
import '../../ui/ui.dart';
import 'habit_data.dart';
import '../../core/streak.dart';

const _shown = 6;

/// Today's habits, to tick.
class HabitsToday extends ConsumerWidget {
  const HabitsToday({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(habitsProvider);
    final today = ref.watch(todayProvider);
    var done = 0;
    for (final habit in habits) {
      if (ref.watch(doneDaysProvider(habit.id)).contains(today)) done++;
    }
    final more = habits.length > _shown;
    return Block(
      title: 'Habits',
      trailing: habits.isEmpty
          ? null
          : Text('${full(done)}/${full(habits.length)}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (habits.isEmpty) const Empty('No habits yet.'),
          for (final habit in habits.take(_shown))
            _HabitRow(habit, key: ValueKey(habit.id)),
          MoreLine(habits.length - _shown),
          if (habits.isEmpty || more)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Btn(
                more ? 'Open habits' : 'Add a habit',
                small: true,
                onPressed: () => goTo(context, 'habits'),
              ),
            ),
        ],
      ),
    );
  }
}

class _HabitRow extends ConsumerWidget {
  const _HabitRow(this.habit, {super.key});

  final Habit habit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final done = ref.watch(doneDaysProvider(habit.id));
    final streak = currentStreak(done, today);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return CheckRow(
      value: done.contains(today),
      text: habit.name,
      trailing: Text(
        '${fmt(streak)} d',
        semanticsLabel: '${days(streak)} streak',
      ),
      onChanged: (value) => tryWrite(
        context,
        () => tickHabit(
          ref.read(reposProvider),
          habit,
          today,
          done: value,
          today: today,
          dayText: formatShortDay(today, order),
        ),
      ),
    );
  }
}
