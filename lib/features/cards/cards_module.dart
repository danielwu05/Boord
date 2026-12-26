import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class CardsModule extends FeatureModule {
  const CardsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'cards',
      title: 'Flashcards',
      icon: Icons.style_outlined,
      group: NavGroup.study,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Flashcards');
}
