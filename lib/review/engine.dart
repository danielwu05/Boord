import 'package:fsrs/fsrs.dart' as fsrs;

import '../core/day.dart';
import '../data/models.dart';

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

  /// The state after [reviews], which all belong to one item and may be in any
  /// order. Null when there is no usable review, so the item is new.
  MemoryState? stateOf(ItemKind kind, List<Review> reviews) {
    final card = _replay(kind, reviews);
    if (card == null) return null;
    return MemoryState(
      due: _due(card),
      lastReview: card.lastReview!,
      stability: card.stability!,
      difficulty: card.difficulty!,
    );
  }

  /// When the item would be due after each grade (1 to 4) given at [now].
  Map<int, DateTime> preview(
    ItemKind kind,
    List<Review> reviews,
    DateTime now,
  ) {
    final card = _replay(kind, reviews);
    return {
      for (final rating in fsrs.Rating.values)
        rating.value: _due(_grade(kind, card, rating, now)),
    };
  }

  /// The chance, from 0 to 1, that the item is remembered at [at]. It changes
  /// once per 24 hours since the last review, as in the FSRS reference.
  double recall(MemoryState state, DateTime at) => _cards.getCardRetrievability(
    fsrs.Card(
      cardId: 0,
      state: fsrs.State.review,
      stability: state.stability,
      difficulty: state.difficulty,
      due: state.due,
      lastReview: state.lastReview,
    ),
    currentDateTime: at,
  );

  fsrs.Card? _replay(ItemKind kind, List<Review> reviews) {
    final sorted = reviews.where((r) => r.counts).toList()
      ..sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    fsrs.Card? card;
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

  /// FSRS counts a day as 24 hours, which can end on the same date when
  /// daylight saving makes a day longer. A gap of days must reach the next one.
  DateTime _due(fsrs.Card card) {
    var due = card.due;
    final last = card.lastReview!;
    if (due.difference(last).inDays >= 1) {
      while (Day.of(due).compareTo(Day.of(last)) <= 0) {
        due = due.add(const Duration(hours: 1));
      }
    }
    return due;
  }
}
