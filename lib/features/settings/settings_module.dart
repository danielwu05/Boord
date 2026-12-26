import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class SettingsModule extends FeatureModule {
  const SettingsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'settings',
      title: 'Settings',
      icon: Icons.settings_outlined,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Settings');
}
