import 'package:flutter/material.dart';

import '../../shell/module.dart';
import 'coming_reviews.dart';
import 'stats_page.dart';

class StatsModule extends FeatureModule {
  const StatsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'stats',
      title: 'Stats',
      icon: Icons.bar_chart_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(
      key: 'fcast',
      title: 'Review forecast',
      builder: _forecast,
      startsHidden: true,
    ),
  ];

  static Widget _page(BuildContext context) => const StatsPage();
  static Widget _forecast(BuildContext context) => const ForecastBlock();
}
