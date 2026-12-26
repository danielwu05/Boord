import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  static Widget _page(BuildContext context) => const HabitsPage();
  static Widget _today(BuildContext context) => const HabitsToday();
}
