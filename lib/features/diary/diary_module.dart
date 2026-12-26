import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class DiaryModule extends FeatureModule {
  const DiaryModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'diary',
      title: 'Diary',
      icon: Icons.menu_book_outlined,
      group: NavGroup.life,
      private: true,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Diary');
}
