import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/page_top.dart';
import 'greeting.dart';

/// The date and a greeting, which follows the time of day while it is open.
class TodayHeader extends ConsumerStatefulWidget {
  const TodayHeader({super.key});

  @override
  ConsumerState<TodayHeader> createState() => _TodayHeaderState();
}

class _TodayHeaderState extends ConsumerState<TodayHeader> {
  late final Timer _timer;
  late String _shown;

  String _greeting() => greeting(
    ref.read(clockProvider).now(),
    ref.read(settingsProvider).userName,
  );

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_greeting() != _shown) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    ref.watch(settingsProvider.select((s) => s.userName));
    return PageTop(
      title: _shown = _greeting(),
      sub: formatLongDay(ref.watch(todayProvider), order),
    );
  }
}
