import 'dart:math';

import '../core/day.dart';
import '../data/models.dart';
import 'engine.dart';

/// How many minutes one item is expected to take.
double reviewMinutes(ReviewMethod method) => switch (method) {
  ReviewMethod.card => 0.15,
  ReviewMethod.blurt || ReviewMethod.session => 10,
  ReviewMethod.quiz => 8,
  ReviewMethod.notes => 6,
  ReviewMethod.rate => 1,
};

/// One card or topic to review.
class QueueItem {
  const QueueItem({
    required this.itemId,
    required this.kind,
    required this.method,
    this.due,
    this.recall,
  });

  final String itemId;
  final ItemKind kind;

  /// The suggested way to review: for a topic, the one used last, or
  /// [ReviewMethod.blurt] when that was a study session.
  final ReviewMethod method;

  /// In UTC. Null for a new card.
  final DateTime? due;

  /// The chance from 0 to 1 that it is remembered now. Null for a new card.
  final double? recall;

  bool get isNew => due == null;

  double get minutes => reviewMinutes(method);
}

/// What to review today. Every list has the lowest recall first.
class ReviewQueue {
  const ReviewQueue({
    required this.dueCards,
    required this.dueTopics,
    required this.overdue,
    required this.postponed,
  });

  /// Cards due today or earlier, then new cards.
  final List<QueueItem> dueCards;
  final List<QueueItem> dueTopics;

  /// The items of [dueCards] and [dueTopics] that were due before today.
  final List<QueueItem> overdue;

  /// Due items left out by the daily cap.
  final List<QueueItem> postponed;

  /// The time for [dueCards] and [dueTopics], rounded up to whole minutes.
  int get minutes {
    final total = [
      ...dueCards,
      ...dueTopics,
    ].fold(0.0, (sum, item) => sum + item.minutes);
    // Adding 0.15 repeatedly can end just above a whole minute.
    return (total - 1e-6).ceil();
  }
}

/// Builds the queue for [today], with recall as of [now].
///
/// An item is due today when it is due before the local day ends. Topics
/// appear after their first review. [dailyCap] limits the different items
/// reviewed in a day, cards and topics together; 0 means no cap. Items already
/// reviewed today count toward it, and may return without a second place. Up to
/// [newPerDay] new cards a day, in the order of [cards], take places that due
/// items leave.
ReviewQueue buildQueue({
  required ReviewEngine engine,
  required Iterable<Flashcard> cards,
  required Iterable<Topic> topics,
  required Iterable<Review> reviews,
  required DateTime now,
  required Day today,
  required int dailyCap,
  required int newPerDay,
}) {
  final history = <(ItemKind, String), List<Review>>{};
  for (final r in reviews) {
    if (r.counts) (history[(r.kind, r.itemId)] ??= []).add(r);
  }
  final doneToday = <(ItemKind, String)>{};
  var startedToday = 0;
  for (final MapEntry(:key, :value) in history.entries) {
    if (!value.any((r) => Day.of(r.at) == today)) continue;
    doneToday.add(key);
    if (key.$1 == ItemKind.card &&
        value.every((r) => Day.of(r.at).compareTo(today) >= 0)) {
      startedToday++;
    }
  }

  final due = <QueueItem>[];
  final newCards = <QueueItem>[];
  void consider(ItemKind kind, String id) {
    final past = history[(kind, id)];
    if (past == null) {
      if (kind == ItemKind.card) {
        newCards.add(
          QueueItem(itemId: id, kind: kind, method: ReviewMethod.card),
        );
      }
      return;
    }
    final state = engine.stateOf(kind, past)!;
    if (Day.of(state.due).compareTo(today) > 0) return;
    due.add(
      QueueItem(
        itemId: id,
        kind: kind,
        method: kind == ItemKind.card ? ReviewMethod.card : _lastMethod(past),
        due: state.due,
        recall: engine.recall(state, now),
      ),
    );
  }

  for (final c in cards) {
    consider(ItemKind.card, c.id);
  }
  for (final t in topics) {
    consider(ItemKind.topic, t.id);
  }
  due.sort((a, b) {
    var order = a.recall!.compareTo(b.recall!);
    if (order == 0) order = a.due!.compareTo(b.due!);
    return order != 0 ? order : a.itemId.compareTo(b.itemId);
  });

  final queued = <QueueItem>[];
  final postponed = <QueueItem>[];
  var places = dailyCap > 0 ? max(0, dailyCap - doneToday.length) : null;
  for (final item in due) {
    if (places == null || doneToday.contains((item.kind, item.itemId))) {
      queued.add(item);
    } else if (places > 0) {
      queued.add(item);
      places--;
    } else {
      postponed.add(item);
    }
  }
  final newLimit = max(0, newPerDay - startedToday);
  queued.addAll(
    newCards.take(places == null ? newLimit : min(newLimit, places)),
  );

  return ReviewQueue(
    dueCards: [
      for (final i in queued)
        if (i.kind == ItemKind.card) i,
    ],
    dueTopics: [
      for (final i in queued)
        if (i.kind == ItemKind.topic) i,
    ],
    overdue: [
      for (final i in queued)
        if (!i.isNew && Day.of(i.due!).compareTo(today) < 0) i,
    ],
    postponed: postponed,
  );
}

ReviewMethod _lastMethod(List<Review> reviews) {
  final last = reviews.reduce((a, b) {
    final byTime = a.at.compareTo(b.at);
    return (byTime != 0 ? byTime : a.id.compareTo(b.id)) > 0 ? a : b;
  });
  return switch (last.method) {
    ReviewMethod.session || ReviewMethod.card => ReviewMethod.blurt,
    final method => method,
  };
}
