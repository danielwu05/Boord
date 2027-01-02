import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'stats_data.dart';

String countReviews(int n) => n == 1 ? '1 review' : '${full(n)} reviews';

/// The reviews of the next [days], one bar a day.
class ComingReviews extends ConsumerWidget {
  const ComingReviews({super.key, required this.days});

  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(comingReviewsProvider(days));
    final today = ref.watch(todayProvider);
    final (order, limit) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.dailyCap)),
    );
    if (counts.every((n) => n == 0)) {
      return const Empty('No reviews coming up.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Bars(
          values: counts,
          label: 'Reviews on each of the next $days days',
          ends: ('Today', '+${days - 1} days'),
          describe: (i) =>
              '${i == 0 ? 'Today' : formatShortDay(today.addDays(i), order)}: '
              '${countReviews(counts[i])}',
        ),
        Text(
          limit > 0
              ? 'Your limit of ${full(limit)} a day moves the rest to later '
                    'days.'
              : 'No daily limit is set. One in Settings evens out busy days.',
          style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
        ),
      ],
    );
  }
}

/// The next two weeks, for Today.
class ForecastBlock extends StatelessWidget {
  const ForecastBlock({super.key});

  @override
  Widget build(BuildContext context) => Block(
    title: 'Review forecast',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        const ComingReviews(days: 14),
        Btn('Open stats', small: true, onPressed: () => goTo(context, 'stats')),
      ],
    ),
  );
}
