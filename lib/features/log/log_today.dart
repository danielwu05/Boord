import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../ui/ui.dart';
import '../../core/streak.dart';

/// The time studied today, and the days in a row with a session.
class StudyToday extends ConsumerWidget {
  const StudyToday({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    var minutes = 0;
    var count = 0;
    final days = <Day>{};
    for (final session in ref.watch(studySessionsProvider)) {
      final day = Day.of(session.at);
      days.add(day);
      if (day != today) continue;
      minutes += session.minutes;
      count++;
    }
    final streak = currentStreak(days, today);
    return Block(
      title: 'Studied today',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              BigNumber(
                value: minutes < 60
                    ? '${minutes}m'
                    : '${full(minutes ~/ 60)}h ${minutes % 60}m',
                label: count == 1 ? '1 session' : '${full(count)} sessions',
              ),
              BigNumber(
                value: fmt(streak),
                exact: full(streak),
                label: 'day streak',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Btn(
            'Log a session',
            small: true,
            onPressed: () => goTo(context, 'log'),
          ),
        ],
      ),
    );
  }
}
