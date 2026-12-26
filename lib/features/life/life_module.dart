import 'package:flutter/material.dart';

import '../../shell/module.dart';
import 'life_page.dart';

class LifeModule extends FeatureModule {
  const LifeModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'life',
      title: 'Weeks of life',
      icon: Icons.grid_on_outlined,
      group: NavGroup.life,
      builder: _page,
    ),
  ];

  static Widget _page(BuildContext context) => const LifePage();
}
