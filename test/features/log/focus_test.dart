import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/log/focus_block.dart';
import 'package:borrd/features/log/focus_state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';

void main() {
  late FakeClock clock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    store.commit('m', [
      const Change.set('topic', 't', {'name': 'Statistics'}),
    ]);
  });

  ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(FocusBlock)),
    listen: false,
  );
  List<StudySession> sessions(WidgetTester tester) =>
      container(tester).read(studySessionsProvider);

  Future<void> open(WidgetTester tester) => pumpAt(
    tester,
    const SingleChildScrollView(child: FocusBlock()),
    store: store,
    clock: clock,
  );

  Future<void> pass(WidgetTester tester, Duration time) async {
    clock.advance(time);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
  }

  testWidgets('a finished round is saved, and the break follows', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('25:00'), findsOneWidget);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Statistics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await pass(tester, const Duration(minutes: 10));
    expect(find.text('15:00'), findsOneWidget);
    expect(sessions(tester), isEmpty);
    await pass(tester, const Duration(minutes: 15));
    expect(find.text('05:00'), findsOneWidget);
    expect(find.text('Start break'), findsOneWidget);
    final saved = sessions(tester).single;
    expect((saved.topicId, saved.minutes), ('t', 25));
    await tester.tap(find.text('Skip break'));
    await tester.pump();
    expect(find.text('Round 2 of 4'), findsOneWidget);
  });

  testWidgets('a round without a topic waits for one', (tester) async {
    await open(tester);
    await tester.tap(find.text('Start'));
    await pass(tester, const Duration(minutes: 25));
    expect(sessions(tester), isEmpty);
    container(tester).read(focusProvider.notifier).setTopic('t');
    await tester.pump();
    expect(sessions(tester).single.minutes, 25);
    expect(container(tester).read(focusProvider).unsaved, 0);
  });

  testWidgets('pausing stops the time', (tester) async {
    await open(tester);
    await tester.tap(find.text('Start'));
    await pass(tester, const Duration(minutes: 5));
    await tester.tap(find.text('Pause'));
    await pass(tester, const Duration(hours: 1));
    expect(find.text('20:00'), findsOneWidget);
    await tester.tap(find.text('Start over'));
    await tester.pump();
    expect(find.text('25:00'), findsOneWidget);
  });

  testWidgets('a round that ended while the app was closed is saved', (
    tester,
  ) async {
    await open(tester);
    container(tester).read(focusProvider.notifier).setTopic('t');
    await tester.tap(find.text('Start'));
    await tester.pump();
    final end = testTime.add(const Duration(minutes: 25));
    await tester.pumpWidget(const SizedBox());
    clock.advance(const Duration(hours: 3));
    await open(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(sessions(tester).single.at.isAtSameMomentAs(end), isTrue);
  });

  testWidgets('the timer fits everywhere', (tester) async {
    final full = Store.memory(clock: clock);
    addTearDown(full.close);
    fillStore(full);
    useStore(full, clock: clock);
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: FocusBlock()),
    );
  });
}
