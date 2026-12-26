import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class LogModule extends FeatureModule {
  const LogModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'log',
      title: 'Study log',
      icon: Icons.edit_note_outlined,
      group: NavGroup.study,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Study log');
}
