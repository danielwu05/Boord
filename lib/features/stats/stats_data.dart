import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../calendar/day_plan.dart';
import 'study_stats.dart';

/// The stats of the last so many days.
final statsProvider = Provider.autoDispose.family<StudyStats, int>(
  (ref, days) => StudyStats.of(
    reviews: ref.watch(reviewsProvider),
    sessions: ref.watch(studySessionsProvider),
    cards: {for (final card in ref.watch(flashcardsProvider)) card.id},
    today: ref.watch(todayProvider),
    days: days,
    now: ref.watch(clockProvider).now(),
  ),
);

/// How many reviews each of the next so many days has, from today on.
final comingReviewsProvider = Provider.autoDispose.family<List<int>, int>((
  ref,
  days,
) {
  final today = ref.watch(todayProvider);
  return [
    for (var i = 0; i < days; i++)
      if (ref.watch(dayQueueProvider(today.addDays(i))).queue case final queue)
        queue.dueCards.length + queue.dueTopics.length,
  ];
});
