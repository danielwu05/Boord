import 'dart:math';

import 'package:fsrs/fsrs.dart' as fsrs;

import '../data/models.dart';

/// How far ahead of this device's clock a review may be dated. Later ones come
/// from a wrong clock and wait until their time.
const clockTolerance = Duration(minutes: 5);

/// The order reviews are replayed in: by time, then id.
int compareReviews(Review a, Review b) {
  final byTime = a.at.compareTo(b.at);
  return byTime != 0 ? byTime : a.id.compareTo(b.id);
}

/// What the model believes about one card or topic. Always computed from its
/// reviews, never stored, so all devices agree.
class MemoryState {
  const MemoryState({
    required this.due,
    required this.lastReview,
    required this.stability,
    required this.difficulty,
  });

  /// When to review next, in UTC.
  final DateTime due;

  /// In UTC.
  final DateTime lastReview;

  /// Days until recall falls to 90%.
  final double stability;

  /// From 1 (easy) to 10 (hard).
  final double difficulty;
}

/// Schedules cards and topics with FSRS.
class ReviewEngine {
  /// [targetRecall] is the recall to schedule for, between 0 and 1 (for
  /// example 0.9). Throws [ArgumentError] outside that range.
  ReviewEngine({required this.targetRecall}) {
    if (!(targetRecall > 0 && targetRecall < 1)) {
      throw ArgumentError.value(targetRecall, 'targetRecall');
    }
  }

  final double targetRecall;

  late final _cards = fsrs.Scheduler(
    desiredRetention: targetRecall,
    enableFuzzing: false,
  );

  // Without short steps every gap is at least one whole day.
  late final _topics = fsrs.Scheduler(
    desiredRetention: targetRecall,
    learningSteps: const [],
    relearningSteps: const [],
    enableFuzzing: false,
  );

  /// The state at [now] after [reviews], which all belong to one item and may
  /// be in any order. Null when no review counts yet, so the item is new.
  ///
  /// Reviews more than [clockTolerance] after [now] are left out, and so are
  /// repeated ids and reviews without a usable grade or time.
  MemoryState? stateOf(ItemKind kind, List<Review> reviews, DateTime now) {
    final card = _replay(kind, null, _known(reviews, now));
    return card == null ? null : _state(card);
  }

  MemoryState _state(fsrs.Card card) => MemoryState(
    due: _due(card),
    lastReview: card.lastReview!,
    stability: card.stability!,
    difficulty: card.difficulty!,
  );

  /// When the item would be due after each grade (1 to 4) given at [now].
  /// Uses the same [reviews] as [stateOf].
  Map<int, DateTime> preview(
    ItemKind kind,
    List<Review> reviews,
    DateTime now,
  ) => previewStates(
    kind,
    reviews,
    now,
  ).map((grade, state) => MapEntry(grade, state.due));

  /// The state after each grade (1 to 4) given at [now].
  Map<int, MemoryState> previewStates(
    ItemKind kind,
    List<Review> reviews,
    DateTime now,
  ) {
    final known = _known(reviews, now);
    // Another device's clock can be slightly ahead, and its reviews are then
    // replayed after the new grade.
    final ahead = known.where((r) => r.at.isAfter(now)).toList();
    final before = _replay(kind, null, known.take(known.length - ahead.length));
    return {
      for (final rating in fsrs.Rating.values)
        rating.value: _state(
          _replay(kind, _grade(kind, before, rating, now), ahead)!,
        ),
    };
  }

  /// The chance, from 0 to 1, that the item is remembered at [at].
  ///
  /// The FSRS forgetting curve over the exact time since the last review. The
  /// fsrs package counts whole days instead, which would rate everything
  /// reviewed in the last 24 hours as certain; the replay still does so, to
  /// match the FSRS reference.
  double recall(MemoryState state, DateTime at) {
    final days =
        max(0, at.difference(state.lastReview).inMicroseconds) /
        Duration.microsecondsPerDay;
    return pow(1 + _factor * days / state.stability, _decay).toDouble();
  }

  /// When the recall of [state] falls to [target], which is between 0 and 1.
  DateTime fallsTo(double target, MemoryState state) {
    final days = state.stability * (pow(target, 1 / _decay) - 1) / _factor;
    return state.lastReview.add(
      Duration(minutes: (min(days, 36500) * Duration.minutesPerDay).round()),
    );
  }

  static final double _decay = -fsrs.defaultParameters[20];
  static final double _factor = pow(0.9, 1 / _decay) - 1;

  List<Review> _known(List<Review> reviews, DateTime now) {
    final limit = now.add(clockTolerance);
    final ids = <String>{};
    return [
      for (final r in reviews)
        if (r.counts && !r.at.isAfter(limit) && ids.add(r.id)) r,
    ]..sort(compareReviews);
  }

  fsrs.Card? _replay(ItemKind kind, fsrs.Card? from, Iterable<Review> sorted) {
    var card = from;
    for (final r in sorted) {
      card = _grade(kind, card, fsrs.Rating.fromValue(r.grade), r.at);
    }
    return card;
  }

  fsrs.Card _grade(
    ItemKind kind,
    fsrs.Card? card,
    fsrs.Rating rating,
    DateTime at,
  ) {
    final utc = at.toUtc();
    final scheduler = kind == ItemKind.card ? _cards : _topics;
    // The due time is given so that the package does not read the clock.
    return scheduler
        .reviewCard(
          card ?? fsrs.Card(cardId: 0, due: utc),
          rating,
          reviewDateTime: utc,
        )
        .card;
  }

  /// The due time in UTC. A gap of whole days ends at the same local time that
  /// many calendar days later, so a clock change never moves it to another date.
  DateTime _due(fsrs.Card card) {
    final days = card.due.difference(card.lastReview!).inDays;
    if (days < 1) return card.due;
    final last = card.lastReview!.toLocal();
    return DateTime(
      last.year,
      last.month,
      last.day + days,
      last.hour,
      last.minute,
      last.second,
      last.millisecond,
      last.microsecond,
    ).toUtc();
  }
}
