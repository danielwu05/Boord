import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/plan/plan_page.dart';
import 'package:borrd/features/plan/study_plan.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

// A Monday.
final _monday = Day(2026, 5, 18);
final _now = _monday.at(6);

StudyPlan _plan(
  PlanSetup setup, {
  List<CalEvent> events = const [],
  List<ScheduleBlock> blocks = const [],
  List<String> topics = const ['a', 'b'],
  DateTime? now,
  Day? until,
}) => StudyPlan.of(
  setup,
  topics: topics,
  events: events,
  blocks: blocks,
  now: now ?? _now,
  until: until,
);

CalEvent _event(int day, int hour, int length) => CalEvent(
  id: 'e$day-$hour',
  title: '',
  start: _monday.addDays(day).at(hour),
  end: _monday.addDays(day).at(hour + length),
);

void main() {
  test('sessions are spread over the days, and topics take turns', () {
    final plan = _plan(const PlanSetup(hours: 3, length: 60, days: {0, 2, 4}));
    expect(
      [for (final s in plan.sessions) s.start],
      [
        for (final d in [0, 2, 4]) _monday.addDays(d).at(14),
      ],
    );
    expect([for (final s in plan.sessions) s.topicId], ['a', 'b', 'a']);
    expect(plan.left, 0);
  });

  test('sessions go around events and busy blocks', () {
    final plan = _plan(
      const PlanSetup(hours: 1, length: 60, days: {0}),
      events: [_event(0, 14, 2)],
      blocks: const [
        ScheduleBlock(id: 'x', name: '', day: 0, hour: 16, length: 2),
        ScheduleBlock(
          id: 'y',
          name: '',
          day: 0,
          hour: 18,
          length: 2,
          reviews: BlockReviews.allowed,
        ),
      ],
    );
    expect(plan.sessions.single.start, _monday.at(18));
  });

  test('without time later in the day, earlier time is taken', () {
    final plan = _plan(
      const PlanSetup(hours: 1, length: 60, days: {0}),
      events: [_event(0, 13, 10)],
    );
    expect(plan.sessions.single.start, _monday.at(12));
  });

  test('sessions of a day have a break between them and never overlap', () {
    final plan = _plan(const PlanSetup(hours: 6, length: 50, days: {0}));
    expect(plan.sessions, hasLength(7));
    for (var i = 1; i < plan.sessions.length; i++) {
      final gap = plan.sessions[i].start.difference(plan.sessions[i - 1].end);
      expect(gap.inMinutes, greaterThanOrEqualTo(10));
    }
  });

  test('what does not fit is counted', () {
    final plan = _plan(
      const PlanSetup(hours: 3, length: 60, days: {0}),
      events: [_event(0, 7, 15)],
    );
    expect(plan.sessions, hasLength(1));
    expect(plan.left, 2);
  });

  test('nothing is planned in the past or from the exam on', () {
    final plan = _plan(
      const PlanSetup(hours: 15, days: {0, 1, 2, 3, 4}, weeks: 4),
      now: _monday.at(20),
      until: _monday.addDays(2),
    );
    for (final session in plan.sessions) {
      expect(session.start.isBefore(_monday.at(20)), isFalse);
      expect(Day.of(session.start).compareTo(_monday.addDays(2)), lessThan(0));
    }
    expect(plan.sessions, isNotEmpty);
  });

  testWidgets('a plan for an exam goes to the calendar and back', (
    tester,
  ) async {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    fillStore(store);
    final exam = Exam(
      id: 'x0',
      name: 'Thermodynamics final',
      day: Day.of(testTime).addDays(12),
      topics: const ['t0', 't3', 't5'],
    );
    await pumpAt(
      tester,
      appPage('plan', args: exam),
      size: const Size(1366, 3000),
      store: store,
      clock: clock,
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanPage)),
      listen: false,
    );
    final before = container.read(calEventsProvider).length;
    expect(find.text('through every topic before the exam'), findsOneWidget);
    await tester.tap(find.text('Add to calendar'));
    await tester.pumpAndSettle();
    final events = container.read(calEventsProvider);
    expect(events.length, greaterThan(before + 7));
    expect(events.map((e) => e.title), contains('Study Thermodynamics'));
  });
}
