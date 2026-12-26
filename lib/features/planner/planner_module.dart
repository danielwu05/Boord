import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class PlannerModule extends FeatureModule {
  const PlannerModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'planner',
      title: 'Planner',
      icon: Icons.checklist_outlined,
      group: NavGroup.plan,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Planner');
}
