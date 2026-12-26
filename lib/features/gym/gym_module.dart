import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class GymModule extends FeatureModule {
  const GymModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'gym',
      title: 'Gym',
      icon: Icons.fitness_center_outlined,
      group: NavGroup.life,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Gym');
}
