import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import 'habit_dialog.dart';
import 'habits_page.dart';
import 'habits_today.dart';

class HabitsModule extends FeatureModule {
  const HabitsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'habits',
      title: 'Habits',
      icon: Icons.check_circle_outline,
      group: NavGroup.life,
      builder: _page,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'habits', title: 'Habits', builder: _today),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('New habit', query))
      const SearchHit.run(
        kind: SearchHit.actions,
        title: 'New habit',
        onOpen: openHabitDialog,
      ),
    if (query.isNotEmpty)
      for (final habit in ref.watch(habitsProvider))
        if (textMatches(habit.name, query))
          SearchHit(kind: 'Habits', title: habit.name, pageId: 'habits'),
  ];

  @override
  List<Notice> notices(Ref ref, Day day) {
    final done = {
      for (final check in ref.watch(habitChecksProvider))
        if (check.day == day && check.done) check.habitId,
    };
    final left = [
      for (final habit in ref.watch(habitsProvider))
        if (!done.contains(habit.id)) habit.name,
    ];
    if (left.isEmpty) return const [];
    return [
      Notice(
        id: 'habits $day',
        kind: NoticeKind.habits,
        title: left.length == 1 ? 'One habit is left' : 'Habits are left',
        text: left.length > 4
            ? '${left.take(3).join(', ')} and ${left.length - 3} more'
            : left.join(', '),
        at: day.at(20),
        until: day.addDays(1).at(0),
        pageId: 'habits',
      ),
    ];
  }

  static Widget _page(BuildContext context) => const HabitsPage();
  static Widget _today(BuildContext context) => const HabitsToday();
}
