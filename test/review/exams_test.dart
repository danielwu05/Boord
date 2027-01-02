import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/review/engine.dart';
import 'package:borrd/review/exams.dart';
import 'package:borrd/review/history.dart';
import 'package:borrd/review/queue.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _today = Day(2026, 5, 20);
final _now = _today.at(12);
final _engine = ReviewEngine(targetRecall: 0.9);

const _card = Flashcard(id: 'c', topicId: 't', front: '', back: '');
const _topic = Topic(id: 't', name: 't');

/// Known well, so that it is normally due in many weeks.
final _reviews = [
  review('c', 4, _today.addDays(-50).at(9), id: 'a'),
  review('c', 4, _today.addDays(-3).at(9), id: 'b'),
];

Exam _exam({
  int days = 10,
  int target = 90,
  bool extraPass = false,
  bool isOn = true,
  List<String> topics = const ['t'],
}) => Exam(
  id: 'x',
  name: 'x',
  day: _today.addDays(days),
  topics: topics,
  target: target,
  extraPass: extraPass,
  isOn: isOn,
);

Day _due(Exam exam, [List<Review>? reviews]) {
  final state = _engine.stateOf(ItemKind.card, reviews ?? _reviews, _now)!;
  final dues = ExamDues(
    engine: _engine,
    today: _today,
    exams: [exam],
    cards: [_card],
  );
  return Day.of(dues.due(ItemKind.card, 'c', state));
}

void main() {
  final normal = Day.of(_engine.stateOf(ItemKind.card, _reviews, _now)!.due);

  test('recall falls to a target when fallsTo says', () {
    final state = _engine.stateOf(ItemKind.card, _reviews, _now)!;
    for (final target in [0.98, 0.95, 0.9, 0.7]) {
      final at = _engine.fallsTo(target, state);
      expect(_engine.recall(state, at), closeTo(target, 0.0005));
    }
  });

  test('a higher target brings an item back earlier', () {
    final far = _exam(days: 300, target: 98);
    expect(_due(far).compareTo(normal), lessThan(0));
    expect(
      _due(far).compareTo(_due(_exam(days: 300, target: 95))),
      lessThan(0),
    );
  });

  test('nothing changes when off, over, today or about other topics', () {
    for (final exam in [
      _exam(isOn: false, extraPass: true),
      _exam(days: 0, extraPass: true),
      _exam(days: -1, extraPass: true),
      _exam(topics: ['other'], extraPass: true),
    ]) {
      expect(_due(exam), normal);
    }
  });

  test('the extra pass comes in the last two days, once', () {
    final due = _due(_exam(extraPass: true));
    expect(due.diff(_today), inInclusiveRange(8, 9));
    // Nothing comes back on the day it was reviewed, or after the exam.
    final seen = [..._reviews, review('c', 3, _today.at(9), id: 'z')];
    expect(_due(_exam(days: 1, extraPass: true), seen), isNot(_today));
  });

  test('what is asked for in the past is due today and not overdue', () {
    // Reviewed so long ago that recall fell below the exam's target yesterday or
    // before, but the normal schedule has not asked for it yet.
    late List<Review> old;
    for (var days = 1; ; days++) {
      old = [
        review('c', 4, _today.addDays(-days - 50).at(9), id: 'a'),
        review('c', 4, _today.addDays(-days).at(9), id: 'b'),
      ];
      final state = _engine.stateOf(ItemKind.card, old, _now)!;
      if (_engine.fallsTo(0.98, state).isBefore(_today.at(0))) break;
    }
    final queue = buildQueue(
      engine: _engine,
      cards: [_card],
      topics: const [_topic],
      history: ReviewHistory(old),
      now: _now,
      today: _today,
      dailyCap: 0,
      newPerDay: 0,
      exams: ExamDues(
        engine: _engine,
        today: _today,
        exams: [_exam(target: 98)],
        cards: [_card],
      ),
    );
    expect(queue.dueCards, hasLength(1));
    expect(queue.overdue, isEmpty);
  });

  ExamForecast forecast(Exam exam) => ExamForecast.of(
    exam,
    engine: _engine,
    history: ReviewHistory(_reviews),
    cards: const [
      _card,
      Flashcard(id: 'new', topicId: 't', front: '', back: ''),
      Flashcard(id: 'other', topicId: 'u', front: '', back: ''),
    ],
    topics: const [_topic],
    now: _now,
    today: _today,
  );

  test('the forecast expects more with exam mode than without', () {
    final on = forecast(_exam(target: 95, extraPass: true));
    final off = forecast(_exam(isOn: false));
    expect(on.recall, greaterThan(off.recall!));
    expect(on.recall, greaterThan(0.95));
    expect(on.perDay, hasLength(10));
    expect(on.perDay.skip(8).reduce((a, b) => a + b), 1);
    expect(off.perDay.every((n) => n == 0), isTrue);
    expect(on.newCards, 1);
    expect(on.byTopic.keys, ['t']);
  });
}
