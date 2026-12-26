import 'dart:math';

import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/review/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _start = DateTime.utc(2022, 11, 29, 12, 30);

/// Later than every review here that is not about future dates.
final _later = DateTime.utc(2030);

void main() {
  final engine = ReviewEngine(targetRecall: 0.9);

  // Both sequences are the published reference tests of the fsrs package.
  test('matches the reference intervals', () {
    final reviews = <Review>[];
    final gaps = <int>[];
    var at = _start;
    for (final grade in [3, 3, 3, 3, 3, 3, 1, 1, 3, 3, 3, 3, 3]) {
      reviews.add(review('c', grade, at));
      final due = engine.stateOf(ItemKind.card, reviews, at)!.due;
      final days = Day.of(due).diff(Day.of(at));
      gaps.add(days);
      at = days == 0 ? due : at.add(Duration(days: days));
    }
    expect(gaps, [0, 4, 14, 45, 135, 372, 0, 0, 2, 5, 10, 20, 40]);
  });

  test('matches the reference memory state', () {
    final reviews = <Review>[];
    var at = _start;
    for (final (grade, days) in [
      (1, 0),
      (3, 0),
      (3, 1),
      (3, 3),
      (3, 8),
      (3, 21),
      (3, 0),
    ]) {
      at = at.add(Duration(days: days));
      reviews.add(review('c', grade, at));
    }
    final state = engine.stateOf(ItemKind.card, reviews, _later)!;
    expect(state.stability, closeTo(49.4472, 0.0001));
    expect(state.difficulty, closeTo(6.8271, 0.0001));
    expect(state.lastReview, at);
  });

  test('order of the reviews does not matter, even at the same instant', () {
    final reviews = [
      for (var i = 0; i < 12; i++)
        // Pairs share an instant and differ in grade, so only the id decides.
        review(
          'c',
          i.isEven ? 1 : 4,
          _start.add(Duration(days: (i ~/ 2) * 5)),
          id: 'r${i.toString().padLeft(2, '0')}',
        ),
    ];
    final expected = engine.stateOf(ItemKind.card, reviews, _later)!;
    for (var seed = 0; seed < 20; seed++) {
      final shuffled = [...reviews]..shuffle(Random(seed));
      final before = [...shuffled];
      final state = engine.stateOf(ItemKind.card, shuffled, _later)!;
      expect(state.stability, expected.stability);
      expect(state.difficulty, expected.difficulty);
      expect(state.due, expected.due);
      expect(shuffled, before, reason: 'the given list is left alone');
    }
  });

  test('without usable reviews there is no state', () {
    expect(engine.stateOf(ItemKind.card, [], _later), isNull);
    expect(
      engine.stateOf(ItemKind.card, [review('c', 0, _start)], _later),
      isNull,
    );
    expect(
      engine.stateOf(ItemKind.card, [review('c', 9, _start)], _later),
      isNull,
    );
    final good = review('c', 3, _start);
    expect(
      engine.stateOf(ItemKind.card, [
        good,
        review('c', 7, _start.add(const Duration(days: 1))),
      ], _later)!.due,
      engine.stateOf(ItemKind.card, [good], _later)!.due,
    );
  });

  test('Again returns a card the same day and a topic the next day', () {
    final now = Day(2026, 5, 5).at(12);
    for (final earlier in <List<int>>[
      [],
      [3, 3],
    ]) {
      final card = [
        for (final (i, g) in earlier.indexed)
          review('c', g, now.subtract(Duration(days: 20 - i))),
      ];
      final topic = [
        for (final (i, g) in earlier.indexed)
          review(
            't',
            g,
            now.subtract(Duration(days: 20 - i)),
            kind: ItemKind.topic,
          ),
      ];
      final cardDue = engine.preview(ItemKind.card, card, now)[1]!;
      expect(Day.of(cardDue), Day.of(now));
      expect(cardDue.isAfter(now), isTrue);
      final topicDue = engine.preview(ItemKind.topic, topic, now);
      for (final due in topicDue.values) {
        expect(Day.of(due).diff(Day.of(now)), greaterThanOrEqualTo(1));
      }
    }
  });

  test('a topic never returns the same day, also on a 25-hour day', () {
    for (final day in everyDay()) {
      final now = day.at(0, 5);
      final due = engine.preview(ItemKind.topic, [], now)[1]!;
      expect(Day.of(due).diff(day), greaterThanOrEqualTo(1), reason: '$day');
    }
  });

  test('preview agrees with the state after that grade', () {
    final past = [review('c', 3, _start), review('c', 3, _start)];
    final now = _start.add(const Duration(days: 6));
    final preview = engine.preview(ItemKind.card, past, now);
    expect(preview.keys, [1, 2, 3, 4]);
    for (final MapEntry(key: grade, value: due) in preview.entries) {
      final state = engine.stateOf(ItemKind.card, [
        ...past,
        review('c', grade, now),
      ], now);
      expect(state!.due, due);
    }
    expect(preview[2]!.isAfter(preview[1]!), isTrue);
    expect(preview[4]!.isAfter(preview[3]!), isTrue);
  });

  test('local and UTC times give the same result', () {
    final utc = engine.stateOf(ItemKind.card, [
      review('c', 4, _start),
    ], _later)!;
    final local = engine.stateOf(ItemKind.card, [
      review('c', 4, _start.toLocal()),
    ], _later)!;
    expect(local.due, utc.due);
    expect(utc.due.isUtc, isTrue);
  });

  test('recall falls from 1 to the target at the due time', () {
    final state = engine.stateOf(ItemKind.topic, [
      review('t', 4, _start, kind: ItemKind.topic),
    ], _later)!;
    expect(engine.recall(state, _start), 1);
    expect(engine.recall(state, state.due), closeTo(0.9, 0.01));
    expect(
      engine.recall(state, state.due.add(const Duration(days: 60)).toLocal()),
      lessThan(0.9),
    );
  });

  test('a higher target gives shorter gaps', () {
    DateTime due(double target) =>
        ReviewEngine(targetRecall: target)
            .stateOf(ItemKind.card, [review('c', 4, _start)], _later)!
            .due;
    expect(due(0.95).isBefore(due(0.9)), isTrue);
    expect(due(0.85).isAfter(due(0.9)), isTrue);
    expect(() => ReviewEngine(targetRecall: 0), throwsArgumentError);
    expect(() => ReviewEngine(targetRecall: 1), throwsArgumentError);
  });

  test('a gap of days keeps the local date and time on every day', () {
    for (final day in everyDay()) {
      for (final now in [day.at(0, 5), day.at(12), day.at(23, 30)]) {
        final preview = engine.preview(ItemKind.topic, [], now);
        expect(
          [for (final due in preview.values) Day.of(due).diff(day)],
          [1, 1, 3, 16],
          reason: '$now',
        );
        final due = preview[1]!;
        expect(due.isUtc, isTrue);
        expect(due, day.addDays(1).at(now.hour, now.minute).toUtc());
      }
    }
  });

  test('recall falls within the first day', () {
    final state = engine.stateOf(ItemKind.card, [
      review('c', 1, _start),
    ], _start)!;
    double after(int hours) =>
        engine.recall(state, _start.add(Duration(hours: hours)));
    expect(after(-1), 1);
    expect(after(0), 1);
    expect(after(1), lessThan(1));
    expect(after(23), lessThan(after(1)));
    // By definition recall is 90% once `stability` days have passed.
    final days = Duration(
      microseconds: (state.stability * Duration.microsecondsPerDay).round(),
    );
    expect(engine.recall(state, _start.add(days)), closeTo(0.9, 1e-6));
  });

  test('reviews from the future wait for their time', () {
    final now = _start.add(const Duration(days: 30));
    final past = review('c', 3, _start);
    final future = review('c', 4, now.add(const Duration(days: 400)));
    final reviews = [future, past];

    expect(engine.stateOf(ItemKind.card, [future], now), isNull);
    expect(engine.stateOf(ItemKind.card, reviews, now)!.lastReview, _start);
    final preview = engine.preview(ItemKind.card, reviews, now);
    expect(preview, engine.preview(ItemKind.card, [past], now));
    for (final MapEntry(key: grade, value: due) in preview.entries) {
      final graded = [...reviews, review('c', grade, now)];
      expect(engine.stateOf(ItemKind.card, graded, now)!.due, due);
    }
    expect(
      engine.stateOf(ItemKind.card, reviews, future.at)!.lastReview,
      future.at,
    );
  });

  test('five minutes of clock difference are accepted', () {
    final edge = review('c', 3, _start.add(const Duration(minutes: 5)));
    final beyond = review(
      'c',
      3,
      _start.add(const Duration(minutes: 5, seconds: 1)),
    );
    expect(engine.stateOf(ItemKind.card, [edge], _start), isNotNull);
    expect(engine.stateOf(ItemKind.card, [beyond], _start), isNull);
    final preview = engine.preview(ItemKind.card, [edge], _start);
    for (final MapEntry(key: grade, value: due) in preview.entries) {
      final graded = [edge, review('c', grade, _start)];
      expect(engine.stateOf(ItemKind.card, graded, _start)!.due, due);
    }
  });

  test('the same review id counts once', () {
    final once = review('c', 3, _start);
    expect(
      engine.stateOf(ItemKind.card, [once, once], _start)!.stability,
      engine.stateOf(ItemKind.card, [once], _start)!.stability,
    );
  });
}
