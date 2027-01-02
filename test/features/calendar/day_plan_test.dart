import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/calendar/day_plan.dart';
import 'package:borrd/features/calendar/review_forecast.dart';
import 'package:borrd/review/queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Wednesday.
final _today = Day(2026, 5, 20);

void main() {
  late FakeClock clock;
  late Store store;
  late ProviderContainer container;

  setUp(() {
    clock = FakeClock(_today.at(12));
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

  void event(String title, DateTime start, DateTime end) => container
      .read(calEventRepoProvider)
      .save(
        CalEvent(id: '', title: title, start: start.toUtc(), end: end.toUtc()),
        message: 'm',
      );
  void block(
    String name,
    int day,
    int hour, {
    int length = 1,
    BlockReviews reviews = BlockReviews.none,
  }) => container
      .read(scheduleBlockRepoProvider)
      .save(
        ScheduleBlock(
          id: '',
          name: name,
          day: day,
          hour: hour,
          length: length,
          reviews: reviews,
        ),
        message: 'm',
      );
  Topic topic(String name) => container
      .read(topicRepoProvider)
      .save(
        Topic(id: '', name: name),
        message: 'm',
      );
  void newCards(String topicId, int count) {
    for (var i = 0; i < count; i++) {
      container
          .read(flashcardRepoProvider)
          .save(
            Flashcard(id: '', topicId: topicId, front: '$i', back: 'b'),
            message: 'm',
          );
    }
  }

  void settings(Settings Function(Settings) change) => container
      .read(settingsRepoProvider)
      .save(change(container.read(settingsProvider)), message: 'm');

  /// The plan once reviews are in it.
  Future<DayPlan> plan(Day day) async {
    container.listen(dayPlanProvider(day), (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 1));
    return container.read(dayPlanProvider(day));
  }

  String two(int n) => '$n'.padLeft(2, '0');
  List<String> lines(DayPlan plan) => [
    for (final item in plan.items)
      '${two(item.start.hour)}:${two(item.start.minute)} ${item.title}',
  ];

  test('events and weekly blocks come in time order', () async {
    event('Dentist', _today.at(10), _today.at(11));
    event('Early', _today.at(6, 30), _today.at(7));
    block('Lecture', 2, 9);
    block('Thursday only', 3, 9);
    expect(lines(await plan(_today)), [
      '06:30 Early',
      '09:00 Lecture',
      '10:00 Dentist',
    ]);
  });

  test('an event is on every day it touches, and no others', () async {
    event('Trip', _today.at(22), _today.addDays(2).at(3));
    expect((await plan(_today.addDays(-1))).items, isEmpty);
    for (var i = 0; i <= 2; i++) {
      expect((await plan(_today.addDays(i))).items, hasLength(1), reason: '$i');
    }
    expect((await plan(_today.addDays(3))).items, isEmpty);
  });

  test('midnight belongs to the day that starts then', () async {
    final next = _today.addDays(1);
    event('Until midnight', _today.at(22), next.at(0));
    event('A moment', next.at(0), next.at(0));
    expect(lines(await plan(_today)), ['22:00 Until midnight']);
    expect((await plan(next)).items.map((i) => i.title), ['A moment']);
  });

  test('a block that runs past midnight is also on the next day', () async {
    block('Night shift', 2, 22, length: 4);
    expect((await plan(_today)).items, hasLength(1));
    final next = (await plan(_today.addDays(1))).items.single;
    expect(next.start, _today.at(22));
    expect((await plan(_today.addDays(2))).items, isEmpty);
  });

  test('reviews of today are placed from now on', () async {
    clock.current = _today.at(14, 10);
    newCards(topic('Physics').id, 20); // 3 minutes
    final p = await plan(_today);
    expect(p.reviewCount, 20);
    expect(p.reviewMinutes, 3);
    expect(p.unplacedMinutes, 0);
    expect(lines(p), ['14:10 Reviews']);
    expect((await plan(_today.addDays(-1))).items, isEmpty);
  });

  test('reports the time that did not fit', () async {
    clock.current = _today.at(22, 58);
    newCards(topic('Physics').id, 20);
    final p = await plan(_today);
    expect(p.items.whereType<PlannedReview>().single.minutes, 2);
    expect(p.unplacedMinutes, 1);
  });

  test('follows the placement settings', () async {
    newCards(topic('Physics').id, 20);
    block('Window', 2, 18, reviews: BlockReviews.window);
    expect(lines(await plan(_today)), ['18:00 Window', '18:00 Reviews']);
    expect((await plan(_today)).withoutUsedWindows.map((i) => i.title), [
      'Reviews',
    ]);
    settings((s) => s.copyWith(useWindows: false));
    expect(lines(await plan(_today)), ['12:00 Reviews', '18:00 Window']);
    settings((s) => s.copyWith(useFreeTime: false));
    final p = await plan(_today);
    expect(p.items.whereType<PlannedReview>(), isEmpty);
    expect(p.unplacedMinutes, 3);
  });

  test('future days count what comes due on that day', () async {
    final physics = topic('Physics');
    container
        .read(reviewRepoProvider)
        .save(
          Review(
            id: '',
            itemId: physics.id,
            kind: ItemKind.topic,
            grade: 3,
            at: _today.at(11),
            method: ReviewMethod.quiz,
          ),
          message: 'm',
        );
    final due = Day.of(
      container
          .read(reviewHistoryProvider)
          .stateOf(
            ItemKind.topic,
            physics.id,
            container.read(reviewEngineProvider),
            clock.now(),
          )!
          .due,
    );
    expect(due.diff(_today), greaterThan(0));
    final p = await plan(due);
    expect(p.reviewCount, 1);
    expect(p.reviewMinutes, 8);
    expect(lines(p), ['07:00 Reviews']);
    expect((await plan(due.addDays(1))).reviewCount, 0);
    final details = container.read(dayReviewsProvider(due));
    expect(details.topics.single.topic, physics);
    expect(details.recall, closeTo(0.9, 0.05));
  });

  void review(
    String id,
    DateTime at, {
    ItemKind kind = ItemKind.topic,
    int grade = 3,
  }) => container
      .read(reviewRepoProvider)
      .save(
        Review(
          id: '',
          itemId: id,
          kind: kind,
          grade: grade,
          at: at.toUtc(),
          method: kind == ItemKind.card ? ReviewMethod.card : ReviewMethod.quiz,
        ),
        message: 'm',
      );
  (int, int) counts(DayPlan plan) => (plan.reviewCount, plan.waitingReviews);

  test('what the daily limit leaves is carried to the next days', () async {
    settings((s) => s.copyWith(dailyCap: 2));
    for (var i = 0; i < 5; i++) {
      review(topic('Topic $i').id, _today.addDays(-60).at(9));
    }
    expect(counts(await plan(_today)), (2, 3));
    // Asked for out of order.
    expect(counts(await plan(_today.addDays(3))), (0, 0));
    final next = await plan(_today.addDays(1));
    expect(counts(next), (2, 1));
    expect(next.reviewMinutes, 16);
    expect(counts(await plan(_today.addDays(2))), (1, 0));
    // Each item is on one day only.
    final names = [
      for (var i = 0; i < 3; i++)
        for (final t
            in container.read(dayReviewsProvider(_today.addDays(i))).topics)
          t.topic!.name,
    ]..sort();
    expect(names, [for (var i = 0; i < 5; i++) 'Topic $i']);
    // The change of a setting counts at once.
    settings((s) => s.copyWith(dailyCap: 0));
    expect(counts(await plan(_today)), (5, 0));
    expect(counts(await plan(_today.addDays(1))), (0, 0));
  });

  test('what is done today counts toward the limit', () async {
    settings((s) => s.copyWith(dailyCap: 2));
    final ids = [for (var i = 0; i < 5; i++) topic('Topic $i').id];
    for (final id in ids) {
      review(id, _today.addDays(-60).at(9));
    }
    review(ids.first, _today.at(10), grade: 4);
    expect(counts(await plan(_today)), (1, 3));
    expect(counts(await plan(_today.addDays(1))), (2, 1));
    review(ids[1], _today.at(11), grade: 4);
    expect(counts(await plan(_today)), (0, 3));
    expect(counts(await plan(_today.addDays(1))), (2, 1));
  });

  test('a day takes the same items as its queue will', () async {
    settings((s) => s.copyWith(dailyCap: 3, newPerDay: 0));
    final subject = topic('Subject').id;
    newCards(subject, 4);
    final cards = [for (final c in container.read(flashcardsProvider)) c.id];
    for (final (i, id) in cards.indexed) {
      review(id, _today.at(4 + i), kind: ItemKind.card, grade: 4);
    }
    for (var i = 0; i < 4; i++) {
      review(topic('Topic $i').id, _today.at(4 + i, 30), grade: 4);
    }
    var day = _today.addDays(1);
    while ((await plan(day)).reviewCount == 0) {
      day = day.addDays(1);
    }
    final p = await plan(day);
    expect(counts(p), (3, 5));
    final queue = buildQueue(
      engine: container.read(reviewEngineProvider),
      cards: container.read(flashcardsProvider),
      topics: container.read(topicsProvider),
      history: container.read(reviewHistoryProvider),
      now: day.at(12),
      today: day,
      dailyCap: 3,
      newPerDay: 0,
    );
    expect(p.reviewMinutes, queue.minutes);
    final forecast = ReviewForecast(
      engine: container.read(reviewEngineProvider),
      today: _today,
      dailyLimit: 3,
      cards: container.read(flashcardsProvider),
      topics: container.read(topicsProvider),
      postponed: const [],
      history: container.read(reviewHistoryProvider),
      now: clock.now(),
    ).on(day).queue;
    List<String> ids(List<QueueItem> items) => [
      for (final i in items) i.itemId,
    ];
    expect(ids(forecast.dueCards), ids(queue.dueCards));
    expect(ids(forecast.dueTopics), ids(queue.dueTopics));
    expect(forecast.dueCards, isNotEmpty);
    expect(forecast.dueTopics, isNotEmpty);
  });

  test('works out the midnights of a day once, not for each event', () async {
    Future<int> asked(Day day) async {
      final counted = _CountedDay(day);
      await plan(counted);
      return counted.count.single;
    }

    // Two days, since a plan is kept.
    event('First', _today.addDays(3).at(9), _today.addDays(3).at(10));
    final few = await asked(_today.addDays(3));
    for (var i = 0; i < 100; i++) {
      event('More', _today.addDays(20).at(9), _today.addDays(20).at(10));
    }
    expect(await asked(_today.addDays(4)), lessThanOrEqualTo(few));
  });

  test('reviews are grouped by topic, most first', () async {
    final a = topic('Algebra'), b = topic('Biology');
    newCards(a.id, 2);
    newCards(b.id, 5);
    newCards('deleted', 1);
    await plan(_today);
    expect(
      [
        for (final t in container.read(dayReviewsProvider(_today)).topics)
          '${t.topic?.name} ${t.count}',
      ],
      ['Biology 5', 'Algebra 2', 'null 1'],
    );
  });

  test('says nothing new when nothing on the day changed', () async {
    var changes = 0;
    await plan(_today);
    container.listen(dayPlanProvider(_today), (_, _) => changes++);
    event('Another day', _today.addDays(5).at(9), _today.addDays(5).at(10));
    container.read(dayPlanProvider(_today));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(changes, 0);
  });

  test('days with a clock change keep their events and blocks', () async {
    // Goes through a year, so it meets the changes of the local time zone.
    for (var i = 0; i < 366; i++) {
      final day = Day(2026, 1, 1).addDays(i);
      if (day.addDays(1).at(0).difference(day.at(0)).inHours == 24) continue;
      event('Morning', day.at(0), day.at(8));
      event('Evening', day.at(20), day.addDays(1).at(0));
      block('Lecture', day.weekday, 9);
      final titles = lines(await plan(day));
      expect(titles, contains('09:00 Lecture'));
      expect(titles, contains('20:00 Evening'));
      expect(titles.first, endsWith('Morning'));
      expect(
        (await plan(day.addDays(1))).items.map((i) => i.title),
        isNot(contains('Evening')),
      );
    }
  });
}

/// Counts how often a time on the day, or on one near it, is worked out.
class _CountedDay implements Day {
  _CountedDay(this._day, [List<int>? count]) : count = count ?? [0];

  final Day _day;
  final List<int> count;

  @override
  DateTime at(int hour, [int minute = 0]) {
    count[0]++;
    return _day.at(hour, minute);
  }

  @override
  Day addDays(int days) => _CountedDay(_day.addDays(days), count);
  @override
  int get year => _day.year;
  @override
  int get month => _day.month;
  @override
  int get date => _day.date;
  @override
  String get key => _day.key;
  @override
  int get weekday => _day.weekday;
  @override
  int diff(Day other) => _day.diff(other);
  @override
  int compareTo(Day other) => _day.compareTo(other);
  @override
  bool operator ==(Object other) => _day == other;
  @override
  int get hashCode => _day.hashCode;
}
