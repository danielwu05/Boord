import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/module.dart';
import 'weather_block.dart';
import 'weather_state.dart';

/// The weather is only a block on Today.
class WeatherModule extends FeatureModule {
  const WeatherModule();

  @override
  List<PageDef> get pages => const [];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(
      key: 'weather',
      title: 'Weather',
      builder: _today,
      startsHidden: true,
    ),
  ];

  @override
  void wake(WidgetRef ref) => ref.read(weatherProvider.notifier).wake();

  static Widget _today(BuildContext context) => const WeatherBlock();
}
