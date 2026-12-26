import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class ReviewModule extends FeatureModule {
  const ReviewModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'review',
      title: 'Review session',
      icon: Icons.replay_outlined,
      group: NavGroup.study,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) =>
      const UnbuiltPage('Review session');
}
