import 'package:flutter/material.dart';

import '../../shell/module.dart';
import '../../shell/unbuilt.dart';

class TopicsModule extends FeatureModule {
  const TopicsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'topics',
      title: 'Topics',
      icon: Icons.topic_outlined,
      group: NavGroup.study,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const UnbuiltPage('Topics');
}
