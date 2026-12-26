import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../review/placement.dart';
import '../../review/queue.dart';

/// Something at a time of the day. [start] and [end] are local, and lie
/// outside the day when it goes on across midnight.
@immutable
sealed class PlanItem {
  const PlanItem(this.start, this.end);

  final DateTime start, end;

  /// As the user typed it, so it can be empty.
  String get title;
  Category get category;

  int get minutes => end.difference(start).inMinutes;
}

final class PlannedEvent extends PlanItem {
  PlannedEvent(this.event) : super(event.start.toLocal(), event.end.toLocal());

  final CalEvent event;

  @override
  String get title => event.title;
  @override
  Category get category => event.category;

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
  Category get category => block.category;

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
  Category get category => Category.review;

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
    this.reviewMinutes = 0,
    this.unplacedMinutes = 0,
  });

  final Day day;

  /// By start: events, weekly blocks (review windows too) and placed reviews.
  final List<PlanItem> items;

  /// The cards and topics to review: the queue for today, what comes due on
  /// the day for later ones, and 0 for past days.
  final int reviewCount;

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
            item.category != Category.review ||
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
  final events = [
    for (final event in ref.watch(calEventsProvider))
      if (_touches(event, day)) event,
  ];
  final blocks = ref.watch(scheduleBlocksProvider);
  final (useWindows, useFreeTime, protectBusy) = ref.watch(
    settingsProvider.select(
      (s) => (s.useWindows, s.useFreeTime, s.protectBusy),
    ),
  );
  final today = ref.watch(todayProvider);
  final queue = ref.watch(_queueProvider(day));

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

  /// The average chance, from 0 to 1, that an item is still remembered when it
  /// comes due. For today it is the chance now. Null when all are new.
  final double? recall;
}

/// The details of a day's reviews. Watch it only while they are shown.
final dayReviewsProvider = Provider.autoDispose.family<DayReviews, Day>((
  ref,
  day,
) {
  final queue = ref.watch(_queueProvider(day));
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

bool _touches(CalEvent event, Day day) {
  final from = day.at(0), to = day.addDays(1).at(0);
  // The end does not belong to an event, but one without a length still has a
  // start.
  return event.start.isBefore(to) &&
      (event.end.isAfter(from) || !event.start.isBefore(from));
}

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

const _nothing = ReviewQueue(
  dueCards: [],
  dueTopics: [],
  overdue: [],
  postponed: [],
);

final _queueProvider = Provider.autoDispose.family<ReviewQueue, Day>((
  ref,
  day,
) {
  final order = day.compareTo(ref.watch(todayProvider));
  if (order < 0 || !ref.watch(_startedProvider)) return _nothing;
  return order == 0
      ? ref.watch(reviewQueueProvider)
      : ref.watch(_laterProvider)[day] ?? _nothing;
});

/// What comes due after today, by day.
final _laterProvider = Provider.autoDispose<Map<Day, ReviewQueue>>((ref) {
  final history = ref.watch(reviewHistoryProvider);
  final engine = ref.watch(reviewEngineProvider);
  final tomorrow = ref.watch(todayProvider).addDays(1).at(0);
  final now = ref.watch(clockProvider).now();
  final cards = <Day, List<QueueItem>>{}, topics = <Day, List<QueueItem>>{};
  void add(Map<Day, List<QueueItem>> days, ItemKind kind, String id) {
    final state = history.stateOf(kind, id, engine, now);
    if (state == null || state.due.isBefore(tomorrow)) return;
    (days[Day.of(state.due)] ??= []).add(
      QueueItem(
        itemId: id,
        kind: kind,
        method: _methodFor(kind, history.lastReview(kind, id, now)!.method),
        due: state.due,
        recall: engine.recall(state, state.due),
      ),
    );
  }

  for (final card in ref.watch(flashcardsProvider)) {
    add(cards, ItemKind.card, card.id);
  }
  for (final topic in ref.watch(topicsProvider)) {
    add(topics, ItemKind.topic, topic.id);
  }
  return {
    for (final day in {...cards.keys, ...topics.keys})
      day: ReviewQueue(
        dueCards: cards[day] ?? const [],
        dueTopics: topics[day] ?? const [],
        overdue: const [],
        postponed: const [],
      ),
  };
});

/// As the queue will suggest it on the day; see [QueueItem.method].
ReviewMethod _methodFor(ItemKind kind, ReviewMethod last) =>
    kind == ItemKind.card
    ? ReviewMethod.card
    : switch (last) {
        ReviewMethod.session || ReviewMethod.card => ReviewMethod.blurt,
        _ => last,
      };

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
