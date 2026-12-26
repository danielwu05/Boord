import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/topics/mastery.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeClock clock;
  late Store store;
  late ProviderContainer container;

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 26, 12));
    store = Store.memory(clock: clock, device: 'a');
    container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    store.close();
  });

  Topic topic(String name) => container
      .read(topicRepoProvider)
      .save(
        Topic(id: '', name: name),
        message: 'seed',
      );
  Flashcard card(Topic topic) => container
      .read(flashcardRepoProvider)
      .save(
        Flashcard(id: '', topicId: topic.id, front: 'f', back: 'b'),
        message: 'seed',
      );
  void review(Model item, int grade, {int daysAgo = 0}) => container
      .read(reviewRepoProvider)
      .save(
        Review(
          id: '',
          itemId: item.id,
          kind: item is Topic ? ItemKind.topic : ItemKind.card,
          grade: grade,
          at: clock.now().subtract(Duration(days: daysAgo)),
          method: item is Topic ? ReviewMethod.session : ReviewMethod.card,
        ),
        message: 'seed',
      );
  int? mastery(Topic topic) => container.read(masteryProvider(topic.id));
  double recall(Model item) {
    final now = clock.now();
    final engine = container.read(reviewEngineProvider);
    final state = container
        .read(reviewHistoryProvider)
        .stateOf(
          item is Topic ? ItemKind.topic : ItemKind.card,
          item.id,
          engine,
          now,
        )!;
    return engine.recall(state, now);
  }

  test('is null while nothing was reviewed', () {
    final t = topic('Optics');
    expect(mastery(t), isNull);
    card(t);
    expect(mastery(t), isNull);
    expect(mastery(const Topic(id: 'gone', name: '')), isNull);
  });

  test('is the average recall of the reviewed cards and the topic itself', () {
    final t = topic('Optics');
    final a = card(t), b = card(t);
    card(t); // Never reviewed, so it does not count.
    review(a, 3);
    expect(mastery(t), 100);

    review(b, 1, daysAgo: 20);
    expect(mastery(t), ((recall(a) + recall(b)) / 2 * 100).round());

    review(t, 3, daysAgo: 9);
    final all = (recall(a) + recall(b) + recall(t)) / 3 * 100;
    expect(mastery(t), all.round());
    expect(all, lessThan(99));
  });

  test('follows cards that are deleted or moved', () {
    final t = topic('Optics'), other = topic('Waves');
    final a = card(t), b = card(t);
    review(a, 3);
    review(b, 1, daysAgo: 20);
    final repo = container.read(flashcardRepoProvider);
    repo.save(b.copyWith(topicId: other.id), message: 'move');
    expect(mastery(t), 100);
    expect(mastery(other), (recall(b) * 100).round());
    repo.delete(a.id, message: 'delete');
    expect(mastery(t), isNull);
  });

  test('falls as time passes, once the day is checked again', () {
    final t = topic('Optics');
    review(t, 3);
    final keep = container.listen(masteryProvider(t.id), (_, _) {});
    expect(keep.read(), 100);
    clock.advance(const Duration(days: 30));
    container.read(todayProvider.notifier).recheck();
    expect(keep.read(), lessThan(95));
  });

  test('one review only computes the mastery of its own topic again', () async {
    final a = topic('Optics'), b = topic('Waves');
    final inA = card(a), inB = card(b);
    review(inA, 1, daysAgo: 20);
    review(inB, 1, daysAgo: 20);
    final watchers = [
      for (final t in [a, b])
        container.listen(masteryProvider(t.id), (_, _) {}),
    ];
    final before = [for (final w in watchers) w.read()];
    // A new result for b would be seen, since its recall is lower by now.
    clock.advance(const Duration(days: 60));

    review(inA, 3);
    await container.pump();
    expect(watchers[0].read(), greaterThan(before[0]!));
    expect(watchers[1].read(), before[1]);

    container
        .read(flashcardRepoProvider)
        .save(inA.copyWith(front: 'edited'), message: 'edit');
    card(a);
    await container.pump();
    expect(watchers[1].read(), before[1]);
  });

  test('counts cards by topic', () {
    final t = topic('Optics');
    expect(container.read(cardCountProvider(t.id)), 0);
    card(t);
    card(t);
    card(topic('Waves'));
    expect(container.read(cardCountProvider(t.id)), 2);
  });
}
