import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class ScheduleModule extends FeatureModule {
  const ScheduleModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'schedule',
      title: 'Schedule',
      icon: Icons.schedule_outlined,
      group: NavGroup.plan,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Schedule');
}
