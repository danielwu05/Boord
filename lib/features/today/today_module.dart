import 'package:flutter/material.dart';

import '../../shell/module.dart';

class TodayModule extends FeatureModule {
  const TodayModule();

  @override
  List<PageDef> get pages => const [
    PageDef(id: 'today', title: 'Today', icon: Icons.today_outlined),
  ];
}
