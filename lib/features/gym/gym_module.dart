import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/module.dart';
import 'gym_data.dart';
import 'gym_page.dart';
import 'gym_today.dart';
import 'session_dialog.dart';

class GymModule extends FeatureModule {
  const GymModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'gym',
      title: 'Gym',
      icon: Icons.fitness_center_outlined,
      group: NavGroup.life,
      builder: _page,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'gym', title: 'Gym progress', builder: _today),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) {
    const log = 'Log gym session';
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return [
      if (query.isEmpty || textMatches(log, query))
        const SearchHit.run(
          kind: SearchHit.actions,
          title: log,
          onOpen: showSessionDialog,
        ),
      if (query.isNotEmpty)
        for (final s
            in ref
                .watch(gymSessionsProvider)
                .where((s) => textMatches(workoutName(s.name), query))
                .take(5))
          SearchHit(
            kind: 'Gym sessions',
            title: workoutName(s.name),
            sub: dateText(sessionDay(s), order),
            pageId: 'gym',
            args: s,
          ),
    ];
  }

  static Widget _page(BuildContext context) => const GymPage();

  static Widget _today(BuildContext context) => const GymTodayBlock();
}
