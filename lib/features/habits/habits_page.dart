import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/page_top.dart';
import '../../ui/ui.dart';
import 'habit_data.dart';
import 'habit_dialog.dart';
import 'habit_grid.dart';

class HabitsPage extends ConsumerWidget {
  const HabitsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(habitsProvider.select((habits) => habits.length));
    final deleted = ref.watch(deletedHabitProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Habits',
          actions: [
            if (count > 1)
              Btn('Reorder', onPressed: () => openReorderDialog(context)),
            Btn(
              'Habit',
              icon: Icons.add,
              primary: true,
              onPressed: () => openHabitDialog(context),
            ),
          ],
        ),
        Block(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (count == 0)
                const Empty('No habits yet. Add one to start a streak.')
              else
                const HabitGrid(),
              if (deleted != null)
                ListRow(
                  text: 'Deleted "${deleted.name}"',
                  trailing: Btn(
                    'Undo',
                    small: true,
                    onPressed: () {
                      ref
                          .read(habitRepoProvider)
                          .save(
                            deleted,
                            message: 'Restored the habit "${deleted.name}"',
                          );
                      ref.read(deletedHabitProvider.notifier).set(null);
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
