import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/module.dart';
import 'schedule_page.dart';
import 'schedule_text.dart';

class ScheduleModule extends FeatureModule {
  const ScheduleModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'schedule',
      title: 'Schedule',
      icon: Icons.schedule_outlined,
      group: NavGroup.plan,
      builder: _page,
    ),
  ];

  static Widget _page(BuildContext context) => const SchedulePage();

  @override
  List<SearchHit> search(Ref ref, String query) {
    if (query.isEmpty) return const [];
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    return [
      for (final block in ref.watch(scheduleBlocksProvider))
        if (textMatches(block.name, query))
          SearchHit(
            kind: 'Schedule',
            title: block.name,
            sub:
                '${longWeekday(block.day)}, '
                '${blockTime(block, time24: time24)}',
            pageId: 'schedule',
          ),
    ];
  }
}
