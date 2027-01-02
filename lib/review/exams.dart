import 'dart:math';

import '../core/day.dart';
import '../data/models.dart';
import 'engine.dart';
import 'history.dart';

/// How many days before an exam the extra pass begins.
const extraPassDays = 2;

/// When items are due once exam mode is taken into account.
///
/// While it is on, an item of the exam's topics returns as soon as its recall
/// falls to the exam's target, and once more in the last two days. It never
/// returns later than without exam mode, nor twice a day because of it. Nothing
/// of this is stored, so it ends by itself on the day of the exam.
class ExamDues {
  ExamDues({
    required this._engine,
    required this.today,
    required Iterable<Exam> exams,
    required Iterable<Flashcard> cards,
  }) {
    final byTopic = <String, List<Exam>>{};
    for (final exam in exams) {
      if (!exam.isOn || exam.day.compareTo(today) <= 0) continue;
      for (final topic in exam.topics) {
        (byTopic[topic] ??= []).add(exam);
      }
    }
    if (byTopic.isEmpty) return;
    for (final MapEntry(:key, :value) in byTopic.entries) {
      _exams[(ItemKind.topic, key)] = value;
    }
    for (final card in cards) {
      if (byTopic[card.topicId] case final exams?) {
        _exams[(ItemKind.card, card.id)] = exams;
      }
    }
  }

  final ReviewEngine _engine;
  final Day today;
  final _exams = <(ItemKind, String), List<Exam>>{};

  /// When the item in [state] is due, in UTC.
  DateTime due(ItemKind kind, String id, MemoryState state) {
    final exams = _exams[(kind, id)];
    return exams == null
        ? state.due
        : examDue(_engine, exams, id, state, today);
  }

  /// When the item would be due after each grade given at [now].
  Map<int, DateTime> preview(
    ItemKind kind,
    String id,
    List<Review> reviews,
    DateTime now,
  ) => _engine
      .previewStates(kind, reviews, now)
      .map((grade, state) => MapEntry(grade, due(kind, id, state)));
}

/// The earliest that [exams] or the normal schedule ask for the item in
/// [state]. What they ask for before [today] is due today, and not overdue.
DateTime examDue(
  ReviewEngine engine,
  Iterable<Exam> exams,
  String id,
  MemoryState state,
  Day today,
) {
  final last = Day.of(state.lastReview);
  final next = last.addDays(1);
  final soonest = (next.compareTo(today) > 0 ? next : today).at(0).toUtc();
  var due = state.due;
  for (final exam in exams) {
    final start = exam.day.at(0).toUtc();
    void ask(DateTime time) {
      final from = time.isBefore(soonest) ? soonest : time;
      if (from.isBefore(due) && from.isBefore(start)) due = from;
    }

    ask(engine.fallsTo(exam.target / 100, state));
    final pass = exam.day.addDays(-extraPassDays);
    if (exam.extraPass && last.compareTo(pass) < 0) {
      // Half of the items on each day.
      final part = id.codeUnits.fold(0, (sum, c) => sum + c) % extraPassDays;
      ask(pass.addDays(part).at(0).toUtc());
    }
  }
  return due;
}

/// What the reviews until an exam are expected to look like, if all of them
/// are done and remembered. The daily limit is not taken into account.
class ExamForecast {
  const ExamForecast({
    required this.recall,
    required this.perDay,
    required this.byTopic,
    required this.newCards,
  });

  factory ExamForecast.of(
    Exam exam, {
    required ReviewEngine engine,
    required ReviewHistory history,
    required Iterable<Flashcard> cards,
    required Iterable<Topic> topics,
    required DateTime now,
    required Day today,
  }) {
    final days = max(0, exam.day.diff(today));
    final perDay = List.filled(days, 0);
    final covered = {
      for (final topic in topics)
        if (exam.topics.contains(topic.id)) topic.id,
    };
    final byTopic = {for (final id in covered) id: <double>[]};
    var newCards = 0;

    void add(ItemKind kind, String id, String topicId) {
      var state = history.stateOf(kind, id, engine, now);
      if (state == null) {
        if (kind == ItemKind.card) newCards++;
        return;
      }
      final reviews = [...history.reviewsOf(kind, id)];
      var day = today;
      for (var step = 0; step < 400; step++) {
        final due = exam.isOn
            ? examDue(engine, [exam], id, state!, day)
            : state!.due;
        final dueDay = Day.of(due);
        if (dueDay.compareTo(day) > 0) day = dueDay;
        if (day.compareTo(exam.day) >= 0) break;
        perDay[day.diff(today)]++;
        // A card that is still being learned returns on the same day.
        for (var again = 0; again < 4; again++) {
          var at = day.at(12).toUtc();
          if (at.isBefore(now)) at = now.toUtc();
          if (!at.isAfter(state!.lastReview)) {
            at = state.lastReview.add(const Duration(minutes: 1));
          }
          if (state.due.isAfter(at) && Day.of(state.due) == day) {
            at = state.due;
          }
          reviews.add(
            Review(
              id: 'forecast ${reviews.length}',
              itemId: id,
              kind: kind,
              grade: 3,
              at: at,
              method: ReviewMethod.card,
            ),
          );
          state = engine.stateOf(kind, reviews, at);
          if (Day.of(state!.due).compareTo(day) > 0) break;
        }
        day = day.addDays(1);
      }
      byTopic[topicId]!.add(engine.recall(state!, exam.day.at(9).toUtc()));
    }

    for (final id in covered) {
      add(ItemKind.topic, id, id);
    }
    for (final card in cards) {
      if (covered.contains(card.topicId)) {
        add(ItemKind.card, card.id, card.topicId);
      }
    }
    double? average(Iterable<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
    return ExamForecast(
      recall: average(byTopic.values.expand((values) => values)),
      perDay: perDay,
      byTopic: byTopic.map((id, values) => MapEntry(id, average(values))),
      newCards: newCards,
    );
  }

  /// The expected recall on the morning of the exam, from 0 to 1. Null when
  /// nothing of it was ever reviewed.
  final double? recall;

  /// Reviews on each day from today until the day before the exam.
  final List<int> perDay;

  /// The same as [recall], for each of its topics that exist.
  final Map<String, double?> byTopic;

  /// Cards without a review. They are in none of the numbers above.
  final int newCards;
}
