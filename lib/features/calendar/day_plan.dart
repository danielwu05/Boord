import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../review/placement.dart';
import 'feeds.dart';
import 'review_forecast.dart';

/// Something at a time of the day. [start] and [end] are local, and lie
/// outside the day when it goes on across midnight.
@immutable
sealed class PlanItem {
  const PlanItem(this.start, this.end);

  final DateTime start, end;

  /// As the user typed it, so it can be empty.
  String get title;

  /// Ids of its tags.
  List<String> get tags => const [];

  int get minutes => end.difference(start).inMinutes;
}

final class PlannedEvent extends PlanItem {
  PlannedEvent(this.event) : super(event.start.toLocal(), event.end.toLocal());

  final CalEvent event;

  @override
  String get title => event.title;
  @override
  List<String> get tags => event.tags;

  @override
  bool operator ==(Object other) =>
      other is PlannedEvent && other.event == event && other.start == start;
  @override
  int get hashCode => event.hashCode;
}

/// A weekly block on one of its days.
final class PlannedBlock extends PlanItem {
  const PlannedBlock(this.block, super.start, super.end);

  final ScheduleBlock block;

  @override
  String get title => block.name;
  @override
  List<String> get tags => block.tags;

  @override
  bool operator ==(Object other) =>
      other is PlannedBlock && other.block == block && other.start == start;
  @override
  int get hashCode => Object.hash(block, start);
}

/// Time for reviews, calculated and never stored.
final class PlannedReview extends PlanItem {
  const PlannedReview(super.start, super.end, {this.part = 0});

  /// 0 for the day's first stretch of reviews, 1 for the next, and so on.
  final int part;

  @override
  String get title => 'Reviews';

  @override
  bool operator ==(Object other) =>
      other is PlannedReview &&
      other.start == start &&
      other.end == end &&
      other.part == part;
  @override
  int get hashCode => Object.hash(start, end, part);
}

/// Everything on one day.
@immutable
class DayPlan {
  const DayPlan({
    required this.day,
    this.items = const [],
    this.reviewCount = 0,
    this.waitingReviews = 0,
    this.reviewMinutes = 0,
    this.unplacedMinutes = 0,
  });

  final Day day;

  /// By start: events, weekly blocks (review windows too) and placed reviews.
  final List<PlanItem> items;

  /// The cards and topics to review, within the daily limit: the queue for
  /// today, a forecast for later days (see [ReviewForecast]), and 0 for past
  /// ones.
  final int reviewCount;

  /// How many more wait for a later day because of the daily limit.
  final int waitingReviews;

  /// The time they are expected to take.
  final int reviewMinutes;

  /// The part of [reviewMinutes] for which the day has no room.
  final int unplacedMinutes;

  /// [items] without the review windows that hold placed reviews, so that the
  /// same time is not listed twice.
  List<PlanItem> get withoutUsedWindows {
    final reviews = items.whereType<PlannedReview>().toList();
    return [
      for (final item in items)
        if (item is! PlannedBlock ||
            item.block.reviews != BlockReviews.window ||
            !reviews.any(
              (r) => r.start.isBefore(item.end) && item.start.isBefore(r.end),
            ))
          item,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is DayPlan &&
      other.day == day &&
      other.reviewCount == reviewCount &&
      other.waitingReviews == waitingReviews &&
      other.reviewMinutes == reviewMinutes &&
      other.unplacedMinutes == unplacedMinutes &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(day, reviewCount, items.length);
}

/// The plan of a day.
///
/// The first time in the life of the app, reviews are added just after the
/// first frame, because building the review queue takes a moment.
final dayPlanProvider = Provider.autoDispose.family<DayPlan, Day>((ref, day) {
  // Once for all events, since local times are slow to work out.
  final from = day.at(0), to = day.addDays(1).at(0);
  final events = [
    for (final event in ref.watch(allEventsProvider))
      if (touches(event, from, to)) event,
  ];
  final blocks = ref.watch(scheduleBlocksProvider);
  final (useWindows, useFreeTime, protectBusy) = ref.watch(
    settingsProvider.select(
      (s) => (s.useWindows, s.useFreeTime, s.protectBusy),
    ),
  );
  final today = ref.watch(todayProvider);
  final (:queue, :waiting) = ref.watch(dayQueueProvider(day));

  final minutes = queue.minutes;
  var placed = const <PlacedReview>[];
  if (minutes > 0) {
    placed = placeReviews(
      day: day,
      minutes: minutes,
      blocks: blocks,
      events: events,
      useWindows: useWindows,
      useFreeTime: useFreeTime,
      protectBusy: protectBusy,
      notBefore: day == today ? ref.watch(clockProvider).now() : null,
    );
    if (day == today) {
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
    }
  }

  final items = <PlanItem>[
    for (final event in events) PlannedEvent(event),
    for (final block in blocks) ..._on(block, day),
    for (final (part, p) in placed.indexed)
      PlannedReview(p.start, p.end, part: part),
  ];
  // Sorting is not stable, so ties keep the order above by index.
  final sorted = items.indexed.toList()
    ..sort((a, b) {
      final order = a.$2.start.compareTo(b.$2.start);
      return order != 0 ? order : a.$1 - b.$1;
    });
  return DayPlan(
    day: day,
    items: List.unmodifiable([for (final (_, item) in sorted) item]),
    reviewCount: queue.dueCards.length + queue.dueTopics.length,
    waitingReviews: waiting,
    reviewMinutes: minutes,
    unplacedMinutes: unplacedMinutes(minutes, placed),
  );
});

/// What a day's reviews are about.
class DayReviews {
  const DayReviews({required this.topics, required this.recall});

  /// Most reviews first. Items whose topic was deleted are together under
  /// null.
  final List<({Topic? topic, int count})> topics;

  /// The average chance, from 0 to 1, that an item is still remembered on the
  /// day. For today it is the chance now. Null when all are new.
  final double? recall;
}

/// The details of a day's reviews. Watch it only while they are shown.
final dayReviewsProvider = Provider.autoDispose.family<DayReviews, Day>((
  ref,
  day,
) {
  final queue = ref.watch(dayQueueProvider(day)).queue;
  final cards = {for (final c in ref.watch(flashcardsProvider)) c.id: c};
  final topics = {for (final t in ref.watch(topicsProvider)) t.id: t};
  final counts = <Topic?, int>{};
  final recalls = <double>[];
  for (final item in [...queue.dueCards, ...queue.dueTopics]) {
    final id = item.kind == ItemKind.topic
        ? item.itemId
        : cards[item.itemId]?.topicId;
    counts.update(topics[id], (n) => n + 1, ifAbsent: () => 1);
    if (item.recall case final recall?) recalls.add(recall);
  }
  final list = [
    for (final MapEntry(:key, :value) in counts.entries)
      (topic: key, count: value),
  ];
  list.sort((a, b) {
    final order = b.count - a.count;
    if (order != 0) return order;
    if (a.topic == null || b.topic == null) return a.topic == null ? 1 : -1;
    return RecordTypes.topic.compare(a.topic!, b.topic!);
  });
  return DayReviews(
    topics: List.unmodifiable(list),
    recall: recalls.isEmpty
        ? null
        : recalls.reduce((a, b) => a + b) / recalls.length,
  );
});

/// Whether [event] is on the days between the midnights [from] and [to].
bool touches(CalEvent event, DateTime from, DateTime to) =>
    // The end does not belong to an event, but one without a length still has
    // a start.
    event.start.isBefore(to) &&
    (event.end.isAfter(from) || !event.start.isBefore(from));

/// [block] as it falls on [day], also when it began the day before.
List<PlannedBlock> _on(ScheduleBlock block, Day day) {
  final result = [
    for (final from in [day.addDays(-1), day])
      if (block.day == from.weekday)
        PlannedBlock(
          block,
          from.at(block.hour),
          from.at(block.hour + block.length),
        ),
  ];
  final start = day.at(0);
  result.removeWhere((b) => b.start.isBefore(start) && !b.end.isAfter(start));
  return result;
}

/// What to review on a day: the queue for today, a forecast for later days, and
/// nothing for past ones.
final dayQueueProvider = Provider.autoDispose.family<DayQueue, Day>((ref, day) {
  final order = day.compareTo(ref.watch(todayProvider));
  if (order < 0 || !ref.watch(_startedProvider)) return noReviews;
  if (order > 0) return ref.watch(_forecastProvider).on(day);
  final queue = ref.watch(reviewQueueProvider);
  return (queue: queue, waiting: queue.postponed.length);
});

final _forecastProvider = Provider.autoDispose<ReviewForecast>(
  (ref) => ReviewForecast(
    engine: ref.watch(reviewEngineProvider),
    today: ref.watch(todayProvider),
    dailyLimit: ref.watch(settingsProvider.select((s) => s.dailyCap)),
    cards: ref.watch(flashcardsProvider),
    topics: ref.watch(topicsProvider),
    postponed: ref.watch(reviewQueueProvider).postponed,
    history: ref.watch(reviewHistoryProvider),
    now: ref.watch(clockProvider).now(),
    exams: ref.watch(examDuesProvider),
  ),
);

/// Whether the first frame that asked for reviews has been drawn.
final _startedProvider = NotifierProvider<_Started, bool>(_Started.new);

class _Started extends Notifier<bool> {
  @override
  bool build() {
    // Runs after the frame that is being built now.
    final timer = Timer(Duration.zero, () => state = true);
    ref.onDispose(timer.cancel);
    return false;
  }
}
