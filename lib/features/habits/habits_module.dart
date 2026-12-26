import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class HabitsModule extends FeatureModule {
  const HabitsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'habits',
      title: 'Habits',
      icon: Icons.check_circle_outline,
      group: NavGroup.life,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Habits');
}
