import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class LifeModule extends FeatureModule {
  const LifeModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'life',
      title: 'Weeks of life',
      icon: Icons.grid_on_outlined,
      group: NavGroup.life,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) =>
      const UnbuiltPage('Weeks of life');
}
