import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/review/engine.dart';
import 'package:borrd/review/history.dart';
import 'package:borrd/review/queue.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _today = Day(2026, 5, 20);
final _now = _today.at(12);
final _engine = ReviewEngine(targetRecall: 0.9);

Flashcard _card(String id) =>
    Flashcard(id: id, topicId: 't', front: '', back: '');

Topic _topic(String id) => Topic(id: id, name: id);

/// One Easy review that makes [itemId] due exactly at [due].
Review _dueAt(String itemId, DateTime due, {ItemKind kind = ItemKind.card}) {
  final any = DateTime.utc(2026, 1, 10, 12);
  final gap = Day.of(_engine.preview(kind, [], any)[4]!).diff(Day.of(any));
  final at = Day.of(due).addDays(-gap).at(due.hour, due.minute);
  return review(itemId, 4, at, kind: kind);
}

ReviewQueue _queue({
  List<String> cards = const [],
  List<String> topics = const [],
  List<Review> reviews = const [],
  DateTime? now,
  Day? today,
  int dailyCap = 0,
  int newPerDay = 20,
}) => buildQueue(
  engine: _engine,
  cards: cards.map(_card),
  topics: topics.map(_topic),
  history: ReviewHistory(reviews),
  now: now ?? _now,
  today: today ?? _today,
  dailyCap: dailyCap,
  newPerDay: newPerDay,
);

List<String> _ids(Iterable<QueueItem> items) => [
  for (final i in items) i.itemId,
];

void main() {
  test('nothing to review gives an empty queue', () {
    final q = _queue();
    expect([q.dueCards, q.dueTopics, q.overdue, q.postponed], everyElement([]));
    expect(q.minutes, 0);
  });

  test('due is by local calendar day', () {
    final q = _queue(
      cards: ['late', 'tomorrow', 'first', 'yesterday'],
      reviews: [
        _dueAt('late', _today.at(23, 30)),
        _dueAt('tomorrow', _today.addDays(1).at(0)),
        _dueAt('first', _today.at(0)),
        _dueAt('yesterday', _today.addDays(-1).at(23, 59)),
      ],
      now: _today.at(0, 10),
    );
    expect(_ids(q.dueCards), unorderedEquals(['late', 'first', 'yesterday']));
    expect(_ids(q.overdue), ['yesterday']);
  });

  test('due today holds on every day of the year', () {
    for (final day in everyDay()) {
      final q = _queue(
        topics: ['in', 'out'],
        reviews: [
          _dueAt('in', day.at(23, 30), kind: ItemKind.topic),
          _dueAt('out', day.addDays(1).at(0, 30), kind: ItemKind.topic),
        ],
        now: day.at(8),
        today: day,
      );
      expect(_ids(q.dueTopics), ['in'], reason: '$day');
      expect(q.overdue, isEmpty, reason: '$day');
    }
  });

  test('lowest recall comes first and items carry what screens show', () {
    final q = _queue(
      cards: ['a', 'b', 'c'],
      reviews: [
        _dueAt('a', _today.at(9)),
        _dueAt('b', _today.addDays(-40).at(9)),
        _dueAt('c', _today.addDays(-10).at(9)),
      ],
    );
    expect(_ids(q.dueCards), ['b', 'c', 'a']);
    final first = q.dueCards.first;
    expect(first.kind, ItemKind.card);
    expect(first.due, _today.addDays(-40).at(9).toUtc());
    expect(first.recall, inExclusiveRange(0, 0.9));
    expect(first.isNew, isFalse);
  });

  test('the cap covers cards and topics and postpones the best known', () {
    final reviews = [
      _dueAt('a', _today.at(9)),
      _dueAt('b', _today.addDays(-40).at(9)),
      _dueAt('t', _today.addDays(-20).at(9), kind: ItemKind.topic),
      _dueAt('u', _today.addDays(-1).at(9), kind: ItemKind.topic),
    ];
    final q = _queue(
      cards: ['a', 'b', 'new'],
      topics: ['t', 'u'],
      reviews: reviews,
      dailyCap: 2,
    );
    expect(_ids(q.dueCards), ['b']);
    expect(_ids(q.dueTopics), ['t']);
    expect(_ids(q.postponed), ['u', 'a']);
    expect(_ids(q.overdue), ['b', 't']);
    final open = _queue(
      cards: ['a', 'b', 'new'],
      topics: ['t', 'u'],
      reviews: reviews,
    );
    expect(open.postponed, isEmpty);
    expect(_ids(open.dueCards), ['b', 'a', 'new']);
  });

  test('reviews already done today use up the cap', () {
    final q = _queue(
      cards: ['a', 'b', 'done', 'again'],
      reviews: [
        _dueAt('a', _today.addDays(-3).at(9)),
        _dueAt('b', _today.addDays(-30).at(9)),
        review('done', 4, _today.at(10)),
        // Comes back within minutes and must not need a second place.
        review('again', 1, _today.at(11)),
        review('again', 1, _today.at(11, 30)),
      ],
      dailyCap: 3,
    );
    expect(_ids(q.dueCards), ['b', 'again']);
    expect(_ids(q.postponed), ['a']);
    final full = _queue(
      cards: ['a', 'done'],
      reviews: [
        _dueAt('a', _today.addDays(-3).at(9)),
        review('done', 4, _today.at(10)),
        review('gone', 4, _today.at(10)),
      ],
      dailyCap: 1,
    );
    expect(full.dueCards, isEmpty);
    expect(_ids(full.postponed), ['a']);
  });

  test('new cards stop at the daily limit, less those started today', () {
    final cards = [for (var i = 0; i < 9; i++) 'n$i'];
    expect(_ids(_queue(cards: cards, newPerDay: 3).dueCards), [
      'n0',
      'n1',
      'n2',
    ]);
    final started = [
      review('n0', 4, _today.at(0, 1)),
      review('n1', 4, _today.addDays(-1).at(23, 59)),
      review('n1', 4, _today.at(9)),
    ];
    final q = _queue(cards: cards, reviews: started, newPerDay: 3);
    expect(_ids(q.dueCards), ['n2', 'n3']);
    expect(q.dueCards.first.isNew, isTrue);
    expect(q.dueCards.first.due, isNull);
    expect(q.dueCards.first.recall, isNull);
    expect(q.overdue, isEmpty);
    expect(_queue(cards: cards, newPerDay: 0).dueCards, isEmpty);
  });

  test('new cards only take places the due items leave', () {
    final q = _queue(
      cards: ['n0', 'n1', 'n2', 'a'],
      reviews: [_dueAt('a', _today.at(9))],
      dailyCap: 2,
    );
    expect(_ids(q.dueCards), ['a', 'n0']);
    expect(q.postponed, isEmpty);
  });

  test('topics enter after their first review only', () {
    final session = review(
      't',
      1,
      _today.addDays(-3).at(9),
      kind: ItemKind.topic,
      method: ReviewMethod.session,
    );
    final q = _queue(topics: ['t', 'untouched'], reviews: [session]);
    expect(_ids(q.dueTopics), ['t']);
    expect(q.dueCards, isEmpty);
  });

  test('reviews of deleted items are ignored', () {
    final q = _queue(reviews: [_dueAt('gone', _today.at(9))]);
    expect(q.dueCards, isEmpty);
    expect(q.postponed, isEmpty);
  });

  test('minutes per item and in total', () {
    expect(reviewMinutes(ReviewMethod.card), 0.15);
    expect(reviewMinutes(ReviewMethod.blurt), 10);
    expect(reviewMinutes(ReviewMethod.quiz), 8);
    expect(reviewMinutes(ReviewMethod.notes), 6);
    expect(reviewMinutes(ReviewMethod.rate), 1);

    final old = _today.addDays(-90).at(9);
    final q = _queue(
      cards: [for (var i = 0; i < 20; i++) 'n$i'],
      topics: ['quiz', 'session'],
      reviews: [
        review('quiz', 3, old, kind: ItemKind.topic, method: ReviewMethod.quiz),
        review(
          'session',
          3,
          old,
          kind: ItemKind.topic,
          method: ReviewMethod.session,
        ),
      ],
    );
    final topics = {for (final t in q.dueTopics) t.itemId: t};
    expect(topics['quiz']!.method, ReviewMethod.quiz);
    expect(topics['quiz']!.minutes, 8);
    expect(topics['session']!.method, ReviewMethod.blurt);
    expect(topics['session']!.minutes, 10);
    expect(q.minutes, 21); // 20 cards are 3 minutes, not 4.
    expect(_queue(cards: ['one']).minutes, 1);
  });

  test('a card failed yesterday comes before a well known one', () {
    final q = _queue(
      cards: ['known', 'failed'],
      reviews: [
        _dueAt('known', _today.at(8)),
        review('failed', 1, _today.addDays(-1).at(10)),
      ],
      now: _today.at(9),
      dailyCap: 1,
    );
    expect(_ids(q.dueCards), ['failed']);
    expect(q.dueCards.single.recall, inExclusiveRange(0.5, 0.9));
    expect(_ids(q.postponed), ['known']);
  });

  test('a review from the future neither hides an item nor counts today', () {
    final future = review('a', 4, _today.addDays(300).at(9));
    final past = _dueAt('a', _today.at(9));
    final q = _queue(cards: ['a', 'n'], reviews: [future, past]);
    expect(_ids(q.dueCards), ['a', 'n']);
    expect(_queue(cards: ['a'], reviews: [future]).dueCards.single.isNew, true);

    final graded = [future, past, review('a', 1, _now)];
    expect(_ids(_queue(cards: ['a'], reviews: graded).dueCards), ['a']);

    final tonight = review('b', 4, _today.at(20));
    final capped = _queue(
      cards: ['a', 'b'],
      reviews: [past, tonight],
      dailyCap: 1,
    );
    expect(_ids(capped.dueCards), ['a']);
  });
}
