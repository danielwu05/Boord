import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/review/history.dart';
import 'package:borrd/review/queue.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'store_helpers.dart' show sync;

const _minute = Duration(minutes: 1);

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

  /// Counts how often [provider] tells its listeners something new.
  int Function() count<T>(ProviderListenable<T> provider) {
    var n = 0;
    container.listen(provider, (_, _) => n++);
    return () => n;
  }

  Review review(
    String itemId,
    int grade,
    DateTime at, {
    String id = '',
    ItemKind kind = ItemKind.card,
  }) => Review(
    id: id,
    itemId: itemId,
    kind: kind,
    grade: grade,
    at: at,
    method: kind == ItemKind.card ? ReviewMethod.card : ReviewMethod.rate,
  );
  void saveReview(Review r) =>
      container.read(reviewRepoProvider).save(r, message: 'm');
  Flashcard addCard(String front) => container
      .read(flashcardRepoProvider)
      .save(
        Flashcard(id: '', topicId: 't', front: front, back: 'b'),
        message: 'm',
      );

  test('the store must be provided', () {
    final empty = ProviderContainer();
    addTearDown(empty.dispose);
    expect(() => empty.read(storeProvider), throwsA(anything));
  });

  group('lists', () {
    test('show a write at once', () {
      final repo = container.read(taskRepoProvider);
      expect(container.read(tasksProvider), isEmpty);
      final a = repo.save(
        const Task(id: '', title: 'a'),
        message: 'm',
      );
      expect(container.read(tasksProvider), [a]);
      final due = repo.save(
        Task(id: '', title: 'b', due: Day(2026, 12, 27)),
        message: 'm',
      );
      expect(container.read(tasksProvider), [due, a]);
      final done = repo.save(a.copyWith(due: Day(2026, 12, 1)), message: 'm');
      expect(container.read(tasksProvider), [done, due]);
      repo.delete(due.id, message: 'm');
      expect(container.read(tasksProvider), [done]);
      expect(() => container.read(tasksProvider).clear(), throwsA(anything));
    });

    test('stay equal to what is stored through many writes', () {
      final repo = container.read(taskRepoProvider);
      container.read(tasksProvider);
      for (var i = 0; i < 200; i++) {
        final id = 't${i * 37 % 23}';
        if (i % 5 == 4) {
          repo.delete(id, message: 'm');
        } else {
          final day = i % 3 == 0 ? null : Day(2026, 1, 1 + i * 7 % 28);
          repo.save(
            Task(id: id, title: '$i', due: day),
            message: 'm',
          );
        }
        expect(container.read(tasksProvider), repo.all());
      }
    });

    test('follow writes made elsewhere', () async {
      container.read(tasksProvider);
      store.commit('sync', [
        const Change.set('task', 'x', {'title': 'x'}),
      ]);
      await pumpEventQueue();
      expect(container.read(tasksProvider).single.title, 'x');
      store.restore(store.history().single.id);
      container.read(taskRepoProvider).delete('x', message: 'm');
      store.restore(store.history().last.id);
      await pumpEventQueue();
      expect(container.read(tasksProvider).single.title, 'x');
    });

    test('change only with their own type, once per write', () async {
      final tasks = count(tasksProvider);
      final goals = count(goalsProvider);
      final reviews = count(reviewHistoryProvider);
      final settings = count(settingsProvider);
      container
          .read(taskRepoProvider)
          .save(
            const Task(id: '', title: 'a'),
            message: 'm',
          );
      await pumpEventQueue();
      expect((tasks(), goals(), reviews(), settings()), (1, 0, 0, 0));
      container.read(reposProvider).commit('m', (batch) {
        batch.save(const Task(id: '', title: 'b'));
        batch.save(const Task(id: '', title: 'c'));
        batch.save(const Goal(id: '', title: 'g'));
      });
      await pumpEventQueue();
      expect((tasks(), goals(), reviews(), settings()), (2, 1, 0, 0));
    });

    test('exist for every model', () {
      final at = clock.now();
      final day = Day.of(at);
      container
          .read(reposProvider)
          .commit(
            'm',
            (batch) => <Model>[
              const Task(id: 'x', title: 'a'),
              const Goal(id: 'x', title: 'a'),
              CalEvent(id: 'x', title: 'a', start: at, end: at),
              const ScheduleBlock(id: 'x', name: 'a', day: 1, hour: 2),
              DiaryEntry(day: day, text: 'a'),
              const Habit(id: 'x', name: 'a'),
              HabitCheck(habitId: 'x', day: day),
              const Topic(id: 'x', name: 'a'),
              const Flashcard(id: 'x', topicId: 'x', front: 'a', back: 'b'),
              const Tag(id: 'x', name: 'a'),
              review('x', 3, at),
              StudySession(id: 'x', topicId: 'x', minutes: 5, at: at),
              const InboxItem(id: 'x', text: 'a'),
              const GymDay(day: 2, name: 'a'),
              GymSession(id: 'x', at: at, name: 'a'),
              const PageLayout(page: 'today', order: ['a']),
            ].forEach(batch.save),
          );
      T read<T>(ProviderListenable<T> p) => container.read(p);
      expect(read(tasksProvider), read(taskRepoProvider).all());
      expect(read(goalsProvider), read(goalRepoProvider).all());
      expect(read(calEventsProvider), read(calEventRepoProvider).all());
      expect(
        read(scheduleBlocksProvider),
        read(scheduleBlockRepoProvider).all(),
      );
      expect(read(diaryEntriesProvider), read(diaryEntryRepoProvider).all());
      expect(read(habitsProvider), read(habitRepoProvider).all());
      expect(read(habitChecksProvider), read(habitCheckRepoProvider).all());
      expect(read(topicsProvider), read(topicRepoProvider).all());
      expect(read(flashcardsProvider), read(flashcardRepoProvider).all());
      expect(read(tagsProvider), read(tagRepoProvider).all());
      expect(read(reviewsProvider), read(reviewRepoProvider).all());
      expect(read(studySessionsProvider), read(studySessionRepoProvider).all());
      expect(read(inboxItemsProvider), read(inboxItemRepoProvider).all());
      expect(read(gymDaysProvider), read(gymDayRepoProvider).all());
      expect(read(gymSessionsProvider), read(gymSessionRepoProvider).all());
      expect(read(pageLayoutsProvider), read(pageLayoutRepoProvider).all());
      expect(read(pageLayoutsProvider), hasLength(1));
    });
  });

  group('settings', () {
    test('start with the defaults and follow writes', () {
      expect(container.read(settingsProvider), const Settings());
      final changed = const Settings().copyWith(dailyCap: 50);
      container.read(settingsRepoProvider).save(changed, message: 'm');
      expect(container.read(settingsProvider), changed);
    });

    test('come only from the record with the right id', () async {
      container.read(settingsProvider);
      store.commit('sync', [
        const Change.set('settings', 'another', {'dailyCap': 7}),
      ]);
      await pumpEventQueue();
      expect(container.read(settingsProvider), const Settings());
      final repo = container.read(settingsRepoProvider);
      expect(repo.all(), isEmpty);
      expect(repo.get('another'), isNull);
      final mine = const Settings().copyWith(dailyCap: 50);
      repo.save(mine, message: 'm');
      expect(repo.all(), [mine]);
      expect(container.read(settingsProvider), mine);
    });

    test('selecting a list tells only of changes to it', () {
      final repo = container.read(settingsRepoProvider);
      void change(Settings Function(Settings) edit) =>
          repo.save(edit(container.read(settingsProvider)), message: 'm');
      change((s) => s.copyWith(tabs: ['diary']));
      final tabs = count(settingsProvider.select((s) => s.tabs));
      final quickAccess = count(settingsProvider.select((s) => s.quickAccess));
      change((s) => s.copyWith(dailyCap: 50));
      container.read(settingsProvider);
      expect((tabs(), quickAccess()), (0, 0));
      change((s) => s.copyWith(tabs: ['gym']));
      container.read(settingsProvider);
      expect((tabs(), quickAccess()), (1, 0));
    });

    test('two changes in a row are both kept', () {
      void change(Settings Function(Settings) edit) => container
          .read(settingsRepoProvider)
          .save(edit(container.read(settingsProvider)), message: 'm');
      change((s) => s.copyWith(dailyCap: 50));
      change((s) => s.copyWith(newPerDay: 10));
      final now = container.read(settingsProvider);
      expect((now.dailyCap, now.newPerDay), (50, 10));
    });

    test('the engine follows target recall only', () {
      final engines = count(reviewEngineProvider);
      final repo = container.read(settingsRepoProvider);
      repo.save(const Settings().copyWith(userName: 'x'), message: 'm');
      container.read(reviewEngineProvider);
      expect(engines(), 0);
      repo.save(
        container.read(settingsProvider).copyWith(targetRecall: 0.8),
        message: 'm',
      );
      expect(container.read(reviewEngineProvider).targetRecall, 0.8);
    });
  });

  test('text conflicts appear and go away', () async {
    final other = Store.memory(clock: clock, device: 'b');
    addTearDown(other.close);
    final day = Day(2026, 12, 26);
    expect(container.read(conflictsProvider), isEmpty);
    container
        .read(diaryEntryRepoProvider)
        .save(
          DiaryEntry(day: day, text: 'one'),
          message: 'm',
        );
    other.commit('m', [
      Change.set('diary', DiaryEntry.idFor(day), const {'text': 'two'}),
    ]);
    sync(store, other);
    await pumpEventQueue();
    final conflict = container.read(conflictsProvider).single;
    container
        .read(reposProvider)
        .commit('m', (batch) => batch.settle(conflict, 'one two'));
    expect(container.read(conflictsProvider), isEmpty);
  });

  group('today', () {
    /// Runs [body] in a widget test, which fails if a timer is left pending.
    void timed(String name, Future<void> Function(WidgetTester) body) =>
        testWidgets(name, (tester) async {
          await body(tester);
          container.dispose();
        });

    timed('changes at local midnight', (tester) async {
      clock.current = DateTime(2026, 12, 26, 23, 58, 30);
      final changes = count(todayProvider);
      expect(container.read(todayProvider), Day(2026, 12, 26));
      Future<void> pass(Duration time) async {
        clock.advance(time);
        await tester.pump(time);
      }

      await pass(_minute);
      await pass(const Duration(seconds: 29));
      expect(changes(), 0);
      await pass(const Duration(seconds: 1, milliseconds: 1));
      expect(container.read(todayProvider), Day(2026, 12, 27));
      expect(changes(), 1);
      await pass(_minute);
      expect(changes(), 1);
    });

    timed('changes at midnight on days when the clocks change', (tester) async {
      // The days of 2018 and 2026 that are not 24 hours long here. São Paulo
      // changed its clocks at midnight itself in 2018.
      final days = [
        for (final year in [2018, 2026])
          for (var d = Day(year, 1, 1); d.year == year; d = d.addDays(1))
            if (d.addDays(1).at(0).difference(d.at(0)) !=
                const Duration(days: 1))
              d,
      ];
      if (days.isEmpty) {
        markTestSkipped('No clock changes in this time zone');
        return;
      }
      container.read(todayProvider);
      for (final short in days) {
        // The nights before and after it.
        for (final day in [short.addDays(-1), short]) {
          final midnight = day.addDays(1).at(0);
          clock.current = midnight.subtract(const Duration(seconds: 30));
          container.read(todayProvider.notifier).recheck();
          expect(container.read(todayProvider), day);
          clock.advance(const Duration(seconds: 29));
          await tester.pump(const Duration(seconds: 29));
          expect(container.read(todayProvider), day);
          clock.advance(const Duration(seconds: 1, milliseconds: 1));
          await tester.pump(const Duration(seconds: 1, milliseconds: 1));
          expect(container.read(todayProvider), day.addDays(1));
        }
      }
    });

    timed('catches up after sleep, when timers stood still', (tester) async {
      container.listen(todayProvider, (_, _) {});
      clock.current = DateTime(2026, 12, 29, 8);
      await tester.pump(_minute);
      expect(container.read(todayProvider), Day(2026, 12, 29));
      // The clock can also be set back.
      clock.current = DateTime(2026, 12, 20, 8);
      await tester.pump(_minute);
      expect(container.read(todayProvider), Day(2026, 12, 20));
    });

    timed('recheck updates at once', (tester) async {
      container.read(todayProvider);
      clock.current = DateTime(2026, 12, 28, 8);
      container.read(todayProvider.notifier).recheck();
      expect(container.read(todayProvider), Day(2026, 12, 28));
    });

    timed('a new time zone tells listeners even on the same day', (
      tester,
    ) async {
      final changes = count(todayProvider);
      clock.current = _ZonedTime(clock.now(), const Duration(hours: 14));
      await tester.pump(_minute);
      expect(changes(), 1);
      await tester.pump(_minute);
      expect(changes(), 1);
    });

    testWidgets('works in a ProviderScope without leaving timers', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
          ],
          child: Consumer(
            builder: (_, ref, _) => Text(
              '${ref.watch(todayProvider)} '
              '${ref.watch(reviewQueueProvider).minutes}',
              textDirection: TextDirection.ltr,
            ),
          ),
        ),
      );
      expect(find.text('2026-12-26 0'), findsOneWidget);
    });
  });

  group('review history', () {
    test('groups reviews by item and follows writes', () async {
      final changes = count(reviewHistoryProvider);
      ReviewHistory history() => container.read(reviewHistoryProvider);
      final at = clock.now();
      saveReview(review('a', 3, at, id: '2'));
      saveReview(review('a', 1, at.subtract(_minute), id: '1'));
      saveReview(review('a', 2, at, id: '3', kind: ItemKind.topic));
      Iterable<String> ids(ItemKind kind) =>
          history().reviewsOf(kind, 'a').map((r) => r.id);
      expect(ids(ItemKind.card), ['1', '2']);
      expect(ids(ItemKind.topic), ['3']);
      expect(changes(), 3);

      store.commit('sync', [
        Change.set('review', '4', review('a', 3, at).toFields()),
      ]);
      await pumpEventQueue();
      expect(ids(ItemKind.card), ['1', '2', '4']);
      expect(changes(), 4);
      store.commit('odd', [const Change.delete('review', '4')]);
      await pumpEventQueue();
      expect(ids(ItemKind.card), ['1', '2']);
    });

    test('adding a review leaves the states of other items', () {
      final now = clock.now();
      final engine = container.read(reviewEngineProvider);
      saveReview(review('a', 3, now));
      final history = container.read(reviewHistoryProvider);
      final state = history.stateOf(ItemKind.card, 'a', engine, now);
      saveReview(review('b', 3, now));
      expect(container.read(reviewHistoryProvider), same(history));
      expect(history.stateOf(ItemKind.card, 'a', engine, now), same(state));
    });
  });

  group('queue', () {
    ReviewQueue queue() => container.read(reviewQueueProvider);
    Iterable<String> cards() => queue().dueCards.map((i) => i.itemId);

    test('follows cards, reviews and settings', () {
      final a = addCard('a');
      final b = addCard('b');
      expect(cards(), [a.id, b.id]);
      saveReview(review(a.id, 4, clock.now()));
      expect(cards(), [b.id]);
      container
          .read(settingsRepoProvider)
          .save(const Settings().copyWith(newPerDay: 0), message: 'm');
      expect(cards(), isEmpty);
    });

    test('ignores reviews of deleted cards', () {
      final a = addCard('a');
      saveReview(review(a.id, 1, clock.now()));
      expect(cards(), [a.id]);
      container
          .read(reposProvider)
          .deleteTopicWithCards(a.topicId, message: 'm');
      expect(cards(), isEmpty);
    });

    test('does not change with unrelated settings or records', () {
      final changes = count(reviewQueueProvider);
      container
          .read(settingsRepoProvider)
          .save(const Settings().copyWith(userName: 'x'), message: 'm');
      container
          .read(taskRepoProvider)
          .save(
            const Task(id: '', title: 'x'),
            message: 'm',
          );
      queue();
      expect(changes(), 0);
    });

    void timed(String name, Future<void> Function(WidgetTester) body) =>
        testWidgets(name, (tester) async {
          await body(tester);
          container.dispose();
        });

    timed('refreshes when a learning card becomes due', (tester) async {
      final a = addCard('a');
      saveReview(review(a.id, 1, clock.now()));
      final due = queue().dueCards.single.due!;
      final wait = due.difference(clock.now());
      expect(wait, lessThanOrEqualTo(_minute));
      var refreshedAt = <DateTime>[];
      container.listen(
        reviewQueueProvider,
        (_, _) => refreshedAt.add(clock.now()),
      );
      clock.advance(wait - const Duration(seconds: 1));
      await tester.pump(wait - const Duration(seconds: 1));
      expect(refreshedAt, isEmpty);
      clock.advance(const Duration(seconds: 1, milliseconds: 1));
      await tester.pump(const Duration(seconds: 1, milliseconds: 1));
      queue();
      expect(refreshedAt, hasLength(1));
      expect(refreshedAt.single.isBefore(due), isFalse);
    });

    timed('refreshes now and then as recall fades', (tester) async {
      final changes = count(reviewQueueProvider);
      for (var i = 0; i < 10; i++) {
        clock.advance(_minute);
        await tester.pump(_minute);
      }
      expect(changes(), inInclusiveRange(1, 2));
    });

    timed('takes in a new day and a recheck after sleep', (tester) async {
      final changes = count(reviewQueueProvider);
      final a = addCard('a');
      saveReview(review(a.id, 4, clock.now()));
      expect(cards(), isEmpty);
      clock.advance(const Duration(days: 40));
      final before = changes();
      container.read(todayProvider.notifier).recheck();
      expect(cards(), [a.id]);
      expect(changes(), greaterThan(before));
      // Also within one day.
      final recall = queue().dueCards.single.recall!;
      clock.advance(const Duration(hours: 5));
      container.read(todayProvider.notifier).recheck();
      expect(queue().dueCards.single.recall, lessThan(recall));
    });
  });
}

/// A time as a device in another time zone would give it.
class _ZonedTime implements DateTime {
  _ZonedTime(this._time, this.timeZoneOffset);

  final DateTime _time;

  @override
  final Duration timeZoneOffset;

  @override
  DateTime toLocal() => this;
  @override
  bool get isUtc => false;
  @override
  int get year => _time.year;
  @override
  int get month => _time.month;
  @override
  int get day => _time.day;
  @override
  int get microsecondsSinceEpoch => _time.microsecondsSinceEpoch;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
