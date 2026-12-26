import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class HistoryModule extends FeatureModule {
  const HistoryModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'history',
      title: 'History',
      icon: Icons.history_outlined,
      inNavigation: false,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('History');
}
