import 'dart:math';

import 'package:borrd/data/models.dart';
import 'package:borrd/review/engine.dart';
import 'package:borrd/review/history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _start = DateTime.utc(2026, 5, 1, 12);
final _now = _start.add(const Duration(days: 10));

void main() {
  final engine = ReviewEngine(targetRecall: 0.9);

  MemoryState? stateOf(
    ReviewHistory history,
    String id, {
    ReviewEngine? with_,
    DateTime? now,
  }) => history.stateOf(ItemKind.card, id, with_ ?? engine, now ?? _now);

  test('a new review recomputes only its own item', () {
    final history = ReviewHistory([
      review('a', 3, _start),
      review('b', 3, _start),
    ]);
    final a = stateOf(history, 'a');
    final b = stateOf(history, 'b');
    expect(stateOf(history, 'a'), same(a));

    history.add(review('a', 4, _now));
    expect(stateOf(history, 'a')!.lastReview, _now);
    expect(stateOf(history, 'b'), same(b));
  });

  test('a changed target recall recomputes', () {
    final history = ReviewHistory([review('a', 4, _start)]);
    final strict = ReviewEngine(targetRecall: 0.95);
    final before = stateOf(history, 'a')!.due;
    final after = stateOf(history, 'a', with_: strict)!.due;
    expect(after.isBefore(before), isTrue);
    expect(
      after,
      strict.stateOf(ItemKind.card, [review('a', 4, _start)], _now)!.due,
    );
    expect(stateOf(history, 'a')!.due, before);
  });

  test('a future review counts from its time on, and not before it', () {
    final future = review('a', 4, _now.add(const Duration(days: 2)));
    final history = ReviewHistory([review('a', 3, _start), future]);
    expect(stateOf(history, 'a')!.lastReview, _start);
    expect(stateOf(history, 'a', now: future.at)!.lastReview, future.at);
    expect(stateOf(history, 'a')!.lastReview, _start);
  });

  test('the same id counts once and a newer version replaces it', () {
    final first = review('a', 3, _start, id: 'x');
    final history = ReviewHistory([first, first])..add(first);
    expect(history.reviewsOf(ItemKind.card, 'a'), [first]);
    final state = stateOf(history, 'a');
    history.add(first.copyWith());
    expect(stateOf(history, 'a'), same(state));

    history.add(first.copyWith(itemId: 'b', grade: 1));
    expect(history.reviewsOf(ItemKind.card, 'a'), isEmpty);
    expect(stateOf(history, 'a'), isNull);
    expect(stateOf(history, 'b'), isNotNull);

    history.add(first.copyWith(itemId: 'b', grade: 0));
    expect(stateOf(history, 'b'), isNull);
  });

  test('remove takes a review out', () {
    final a = review('a', 3, _start);
    final history = ReviewHistory([a, review('a', 4, _now, id: 'x')]);
    stateOf(history, 'a');
    history.remove('x');
    history.remove('unknown');
    expect(stateOf(history, 'a')!.lastReview, _start);
    history.remove(a.id);
    expect(stateOf(history, 'a'), isNull);
  });

  test('update follows a full list and keeps untouched states', () {
    final a = review('a', 3, _start);
    final b = review('b', 3, _start);
    final history = ReviewHistory([a, b, review('c', 3, _start)]);
    final keptA = stateOf(history, 'a');
    stateOf(history, 'b');
    history.update([
      a.copyWith(),
      b.copyWith(grade: 1),
      review('d', 3, _start),
    ]);
    expect(stateOf(history, 'a'), same(keptA));
    expect(
      stateOf(history, 'b')!.stability,
      engine.stateOf(ItemKind.card, [review('b', 1, _start)], _now)!.stability,
    );
    expect(stateOf(history, 'c'), isNull);
    expect(stateOf(history, 'd'), isNotNull);
  });

  test('a card and a topic with the same id are separate', () {
    final history = ReviewHistory([
      review('a', 3, _start),
      review('a', 1, _now, kind: ItemKind.topic),
    ]);
    expect(stateOf(history, 'a')!.lastReview, _start);
    expect(
      history.stateOf(ItemKind.topic, 'a', engine, _now)!.lastReview,
      _now,
    );
  });

  test('any order of edits agrees with a fresh replay', () {
    final random = Random(7);
    final engines = [engine, ReviewEngine(targetRecall: 0.85)];
    final history = ReviewHistory();
    final all = <String, Review>{};
    for (var step = 0; step < 1500; step++) {
      final id = 'r${random.nextInt(60)}';
      if (random.nextInt(5) == 0) {
        history.remove(id);
        all.remove(id);
      } else {
        final r = review(
          'i${random.nextInt(4)}',
          random.nextInt(5),
          _start.add(Duration(hours: random.nextInt(600))),
          id: id,
        );
        history.add(r);
        all[id] = r;
      }
      final now = _start.add(Duration(hours: random.nextInt(600)));
      final e = engines[random.nextInt(2)];
      final item = 'i${random.nextInt(4)}';
      final mine = [
        for (final r in all.values)
          if (r.itemId == item) r,
      ];
      final expected = e.stateOf(ItemKind.card, mine, now);
      final actual = history.stateOf(ItemKind.card, item, e, now);
      expect(actual?.due, expected?.due);
      expect(actual?.stability, expected?.stability);
      expect(actual?.difficulty, expected?.difficulty);
    }
  });
}
