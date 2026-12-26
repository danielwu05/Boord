import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class CalendarModule extends FeatureModule {
  const CalendarModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'calendar',
      title: 'Calendar',
      icon: Icons.calendar_month_outlined,
      group: NavGroup.plan,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Calendar');
}
