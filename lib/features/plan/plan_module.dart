import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/module.dart';
import 'plan_page.dart';

class PlanModule extends FeatureModule {
  const PlanModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'plan',
      title: 'Study plan',
      icon: Icons.auto_awesome_motion_outlined,
      group: NavGroup.plan,
      builder: _page,
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Make a study plan', query))
      const SearchHit.action(title: 'Make a study plan', pageId: 'plan'),
  ];

  static Widget _page(BuildContext context) => const PlanPage();
}
