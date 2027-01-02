import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/today/quick_access.dart';
import 'package:borrd/features/today/today_header.dart';
import 'package:borrd/features/today/today_module.dart';
import 'package:borrd/features/today/todo_block.dart';
import 'package:borrd/features/today/todo_list.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/page_blocks.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../diary/helpers.dart' show FailingStore;
import '../settings/pump_app.dart';

final today = Day(2026, 12, 26);

void main() {
  late FakeClock clock;
  late Store store;
  late Repos repos;
  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    repos = Repos(store, clock: clock);
    addTearDown(() {
      repos.dispose();
      store.close();
    });
  });

  Task addTask(String title, {Day? due, int minutes = 15, DateTime? doneAt}) =>
      repos
          .of(RecordTypes.task)
          .save(
            Task(
              id: '',
              title: title,
              due: due,
              minutes: minutes,
              doneAt: doneAt,
            ),
            message: 'Added a task',
          );

  /// A topic whose last recall was long ago, so that it is due.
  Topic addTopic(String name, {int cards = 0}) => repos.commit('Topic', (b) {
    final topic = b.save(Topic(id: '', name: name));
    b.save(
      Review(
        id: '',
        itemId: topic.id,
        kind: ItemKind.topic,
        grade: 3,
        at: testTime.subtract(const Duration(days: 60)),
        method: ReviewMethod.quiz,
      ),
    );
    for (var i = 0; i < cards; i++) {
      b.save(Flashcard(id: '', topicId: topic.id, front: '$i', back: '$i'));
    }
    return topic;
  });

  void saveSettings(Settings Function(Settings) change) => repos
      .of(RecordTypes.settings)
      .save(
        change(
          repos.of(RecordTypes.settings).get('settings') ?? const Settings(),
        ),
        message: 'Settings',
      );

  final pages = [
    FakeModule(
      pages: [
        fakePage('today', 'Today'),
        fakePage('planner', 'Planner'),
        fakePage('review', 'Review session'),
        fakePage('log', 'Study log'),
        fakePage('cards', 'Flashcards'),
        fakePage('diary', 'Diary', private: true),
        fakePage('calendar', 'Calendar'),
        fakePage('gym', 'Gym'),
        fakePage('habits', 'Habits'),
      ],
    ),
  ];

  Future<ProviderContainer> show(WidgetTester tester, Widget child) async {
    final container = await pumpWith(
      tester,
      child,
      store: store,
      clock: clock,
      modules: pages,
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder inRow(String title, String text) => find.descendant(
    of: find
        .ancestor(
          of: find.text(title),
          matching: find.byWidgetPredicate(
            (w) => w is CheckRow || w is ListRow,
          ),
        )
        .first,
    matching: find.text(text),
  );

  group('the header', () {
    testWidgets('greets by time of day and name', (tester) async {
      saveSettings((s) => s.copyWith(userName: 'Ana'));
      await show(tester, const TodayHeader());
      expect(find.text('Good morning, Ana'), findsOneWidget);
      expect(find.text('Saturday 26 December'), findsOneWidget);
    });

    testWidgets('changes at noon while it is open', (tester) async {
      clock.current = DateTime(2026, 12, 26, 11, 59, 30);
      await show(tester, const TodayHeader());
      expect(find.text('Good morning'), findsOneWidget);
      clock.advance(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Good afternoon'), findsOneWidget);
    });
  });

  group("today's list", () {
    testWidgets('has reviews first, then tasks that are due or late', (
      tester,
    ) async {
      addTask('Tomorrow', due: today.addDays(1));
      addTask('Some day');
      addTask('Now', due: today);
      addTask('Late', due: today.addDays(-2));
      addTask('Done last week', due: today, doneAt: DateTime(2026, 12, 20));
      addTopic('Entropy', cards: 20);
      await show(tester, const TodoBlock());
      final titles = ['Review 20 flashcards', 'Revisit Entropy', 'Late', 'Now'];
      final tops = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
      expect(tops, [...tops]..sort());
      for (final absent in ['Tomorrow', 'Some day', 'Done last week']) {
        expect(find.text(absent), findsNothing);
      }
      expect(inRow('Late', '15 min · due Thu 24 Dec'), findsOneWidget);
      expect(inRow('Revisit Entropy', '8 min · quiz'), findsOneWidget);
      // 3 + 8 + 15 + 15
      expect(find.text('41 min left'), findsOneWidget);
    });

    testWidgets('is empty in words', (tester) async {
      await show(tester, const TodoBlock());
      expect(find.text('Nothing on the list for today.'), findsOneWidget);
      expect(find.text('all done'), findsNothing);
    });

    testWidgets('shows tasks in the first frame and reviews after it', (
      tester,
    ) async {
      addTask('Read', due: today);
      addTopic('Entropy');
      await loadFonts(tester);
      final states = <bool>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              states.add(ref.watch(queueOnTodayProvider) != null);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(states, [false]);
      await tester.pump();
      expect(states, [false, true]);
    });

    testWidgets('ticks a task off, and opens it again', (tester) async {
      final task = addTask('Read', due: today);
      await show(tester, const TodoBlock());
      final box = find.byType(CheckBox);
      await tap(tester, box);
      expect(repos.of(RecordTypes.task).get(task.id)!.doneAt, testTime.toUtc());
      expect(
        store.history(limit: 1).single.message,
        'Finished the task "Read"',
      );
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('all done'), findsOneWidget);
      expect(find.text('Not today'), findsNothing);
      await tap(tester, box);
      expect(repos.of(RecordTypes.task).get(task.id)!.doneAt, isNull);
      expect(find.text('15 min left'), findsOneWidget);
    });

    testWidgets('leads to the planner and the reviews', (tester) async {
      final task = addTask('Read', due: today);
      final topic = addTopic('Entropy', cards: 1);
      final container = await show(tester, const TodoBlock());
      Visit visit() => container.read(navProvider);
      await tap(tester, find.text('Read'));
      expect((visit().page, visit().args), ('planner', task));
      await tap(tester, find.text('Review 1 flashcard'));
      expect((visit().page, visit().args), ('review', ItemKind.card));
      await tap(tester, find.text('Revisit Entropy'));
      expect(visit().args, [topic]);
    });

    testWidgets('fits in the time there is, also after a restart', (
      tester,
    ) async {
      addTask('Long', due: today, minutes: 90);
      addTask('Short', due: today, minutes: 20);
      await show(tester, const TodoBlock());
      expect(find.text('1 h 50 min left'), findsOneWidget);
      await tap(tester, find.text('30 min'));
      expect(find.text('Long'), findsNothing);
      expect(find.text('Short'), findsOneWidget);
      expect(find.textContaining("1 more doesn't fit in 30 min"), findsOne);
      await show(tester, const TodoBlock());
      expect(find.text('Long'), findsNothing);
      await tap(tester, find.text('All of it'));
      expect(find.text('Long'), findsOneWidget);
    });

    testWidgets('shows a long list in parts', (tester) async {
      for (var i = 0; i < 12; i++) {
        addTask('Task $i', due: today);
      }
      await show(tester, const TodoBlock());
      expect(find.text('Task 7'), findsOneWidget);
      expect(find.text('Task 8'), findsNothing);
      await tap(tester, find.text('Show 4 more'));
      expect(find.text('Task 11'), findsOneWidget);
    });
  });

  group('the habits that are left', () {
    late List<Habit> habits;

    setUp(() {
      habits = [
        for (final name in ['Run', 'Read', 'Water'])
          repos
              .of(RecordTypes.habit)
              .save(
                Habit(id: '', name: name),
                message: 'h',
              ),
      ];
    });

    void tick(Habit habit, {Day? day, bool done = true}) => repos
        .of(RecordTypes.habitCheck)
        .save(
          HabitCheck(habitId: habit.id, day: day ?? today, done: done),
          message: 'Ticked',
        );

    testWidgets('are one row that opens their page, gone when all are ticked', (
      tester,
    ) async {
      addTask('Read', due: today);
      tick(habits[0]);
      tick(habits[1], day: today.addDays(-1));
      tick(habits[2], done: false);
      final container = await show(tester, const TodoBlock());
      final row = find.text('2 habits left today');
      expect(inRow('2 habits left today', '10 min'), findsOneWidget);
      expect(inRow('2 habits left today', 'Habit'), findsOneWidget);
      expect(find.text('25 min left'), findsOneWidget);
      expect(
        tester.getTopLeft(row).dy,
        greaterThan(tester.getTopLeft(find.text('Read')).dy),
      );
      await tap(tester, row);
      expect(container.read(navProvider).page, 'habits');

      container
          .read(habitCheckRepoProvider)
          .save(
            HabitCheck(habitId: habits[1].id, day: today),
            message: 't',
          );
      await tester.pumpAndSettle();
      expect(find.text('1 habit left today'), findsOneWidget);
      container
          .read(habitCheckRepoProvider)
          .save(
            HabitCheck(habitId: habits[2].id, day: today),
            message: 't',
          );
      await tester.pumpAndSettle();
      expect(find.textContaining('left today'), findsNothing);
    });

    testWidgets('count against the time there is, and can wait', (
      tester,
    ) async {
      addTask('Long', due: today, minutes: 20);
      await show(tester, const TodoBlock());
      await tap(tester, find.text('30 min'));
      // 20 + 15
      expect(find.textContaining('habits left'), findsNothing);
      expect(find.textContaining("1 more doesn't fit in 30 min"), findsOne);
      await tap(tester, find.text('1 h'));
      expect(find.text('3 habits left today'), findsOneWidget);
      await tap(tester, find.text('Not today').last);
      expect(find.textContaining('habits left'), findsNothing);
      expect(find.text('Bring back 1 moved to tomorrow'), findsOneWidget);
    });
  });

  testWidgets('what cannot be stored is said, and nothing changes', (
    tester,
  ) async {
    final task = addTask('Read', due: today);
    final broken = FailingStore(store);
    await pumpWith(
      tester,
      const Column(children: [TodoBlock(), QuickAccess()]),
      store: broken,
      clock: clock,
      modules: pages,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Edit'));
    broken.failing = true;
    for (final press in [
      find.byType(CheckBox),
      find.text('Not today'),
      find.text('30 min'),
      find.text('Gym'),
    ]) {
      await tap(tester, press);
      expect(find.textContaining('disk full'), findsOneWidget);
      await tap(tester, find.text('Close'));
    }
    expect(find.text('Read'), findsOneWidget);
    expect(repos.of(RecordTypes.task).get(task.id)!.doneAt, isNull);
    expect(tester.takeException(), isNull);
  });

  group('not today', () {
    testWidgets('hides an item until tomorrow and keeps its due date', (
      tester,
    ) async {
      final task = addTask('Read', due: today);
      final commits = store.history().length;
      await show(tester, const TodoBlock());
      await tap(tester, find.text('Not today'));
      expect(find.text('Read'), findsNothing);
      expect(find.text('Nothing on the list for today.'), findsNothing);
      expect(find.text('all done'), findsNothing);
      expect(repos.of(RecordTypes.task).get(task.id)!.due, today);
      expect(store.history(), hasLength(commits));

      // After a restart.
      final container = await show(tester, const TodoBlock());
      expect(find.text('Read'), findsNothing);
      expect(find.text('Bring back 1 moved to tomorrow'), findsOneWidget);

      // At midnight.
      clock.current = DateTime(2026, 12, 27, 0, 0, 1);
      container.read(todayProvider.notifier).recheck();
      await tester.pumpAndSettle();
      expect(find.text('Read'), findsOneWidget);
      expect(find.textContaining('Bring back'), findsNothing);
    });

    testWidgets('can be taken back', (tester) async {
      addTask('Read', due: today);
      addTopic('Entropy', cards: 3);
      await show(tester, const TodoBlock());
      for (var i = 0; i < 3; i++) {
        await tap(tester, find.text('Not today').first);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Not today'), findsNothing);
      await tap(tester, find.text('Bring back 3 moved to tomorrow'));
      expect(find.text('Not today'), findsNWidgets(3));
    });

    testWidgets('a double tap puts off one item', (tester) async {
      for (final title in ['A', 'B', 'C']) {
        addTask(title, due: today);
      }
      await show(tester, const TodoBlock());
      final place = tester.getCenter(find.text('Not today').first);
      await tester.tapAt(place);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(place);
      await tester.pumpAndSettle();
      expect(find.text('Bring back 1 moved to tomorrow'), findsOneWidget);
    });

    testWidgets('survives a damaged stored value', (tester) async {
      addTask('Read', due: today);
      for (final damaged in [
        '{',
        '[]',
        '{"day":"2026-12-26","ids":[1,null]}',
      ]) {
        store.setDeviceValue(NotToday.deviceKey, damaged);
        await show(tester, const TodoBlock());
        expect(find.text('Read'), findsOneWidget);
      }
    });
  });

  group('fixed events', () {
    setUp(() {
      repos.commit('Plan', (batch) {
        batch
          ..save(
            CalEvent(
              id: '',
              title: 'Dentist',
              start: today.at(15),
              end: today.at(16),
            ),
          )
          ..save(
            ScheduleBlock(
              id: '',
              name: 'Calculus',
              day: today.weekday,
              hour: 8,
              reviews: BlockReviews.none,
            ),
          )
          ..save(
            ScheduleBlock(
              id: '',
              name: 'Library',
              day: today.weekday,
              hour: 10,
              reviews: BlockReviews.allowed,
            ),
          );
      });
    });

    testWidgets('are one line in the list style only', (tester) async {
      await show(tester, const TodoBlock());
      expect(find.textContaining('Fixed today'), findsNothing);
      saveSettings((s) => s.copyWith(planningStyle: PlanningStyle.list));
      await show(tester, const TodoBlock());
      expect(
        find.text('Fixed today: 08:00 Calculus · 15:00 Dentist'),
        findsOneWidget,
      );
    });
  });

  group('quick access', () {
    testWidgets('opens pages in the chosen order', (tester) async {
      final container = await show(tester, const QuickAccess());
      final tops = [
        for (final title in ['Study log', 'Flashcards', 'Diary', 'Calendar'])
          tester.getCenter(find.text(title)),
      ];
      expect(
        [for (final t in tops) t.dx],
        [
          ...[for (final t in tops) t.dx]..sort(),
        ],
      );
      await tap(tester, find.text('Flashcards'));
      expect(container.read(navProvider).page, 'cards');
    });

    testWidgets('can be edited, down to nothing', (tester) async {
      await show(tester, const QuickAccess());
      await tap(tester, find.text('Edit'));
      expect(find.text('Today'), findsNothing);
      await tap(tester, find.text('Gym'));
      expect(
        store.history(limit: 1).single.message,
        'Added Gym to quick access',
      );
      for (final title in ['Study log', 'Flashcards', 'Diary', 'Calendar']) {
        await tap(tester, find.text(title));
      }
      await tap(tester, find.text('Done'));
      expect(find.text('Gym'), findsOneWidget);
      expect(find.text('Calendar'), findsNothing);
      await tap(tester, find.text('Edit'));
      await tap(tester, find.text('Gym'));
      await tap(tester, find.text('Done'));
      expect(find.textContaining('No shortcuts yet'), findsOneWidget);
    });

    testWidgets('keeps a locked page for later', (tester) async {
      final container = await show(tester, const QuickAccess());
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Diary'), findsNothing);
      await tap(tester, find.text('Edit'));
      await tap(tester, find.text('Gym'));
      container.read(privateHiddenProvider.notifier).set(false);
      await tap(tester, find.text('Done'));
      expect(find.text('Diary'), findsOneWidget);
    });
  });

  testWidgets('collects the blocks of every module, the list hidden', (
    tester,
  ) async {
    final container = await pumpWith(
      tester,
      const TodayHeader(),
      store: store,
      clock: clock,
      modules: [
        const TodayModule(),
        FakeModule(todayBlocks: [fakeBlock('agenda'), fakeBlock('gym')]),
      ],
    );
    final blocks = container.read(pageBlocksProvider(todayPage));
    expect([for (final b in blocks.shown) b.key], ['agenda', 'gym', 'quick']);
    expect([for (final b in blocks.hidden) b.key], ['todo']);
  });

  group('fits everywhere', () {
    Widget all() => const SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [TodayHeader(), TodoBlock(), QuickAccess()],
      ),
    );

    testWidgets('empty', (tester) async {
      await expectNoOverflowEverywhere(tester, (_) => all());
    });

    testWidgets('with much to do', (tester) async {
      final long = 'Prepare the presentation about ' * 3;
      for (var i = 0; i < 9; i++) {
        addTask('$long$i', due: today.addDays(-i), minutes: 125);
      }
      repos
          .of(RecordTypes.habit)
          .save(
            const Habit(id: '', name: 'Run'),
            message: 'h',
          );
      addTopic('Donaudampfschifffahrtsgesellschaftskapitän $long', cards: 30);
      repos
          .of(RecordTypes.calEvent)
          .save(
            CalEvent(
              id: '',
              title: long,
              start: today.at(15),
              end: today.at(16),
            ),
            message: 'Added an event',
          );
      saveSettings(
        (s) => s.copyWith(
          userName: 'Maximiliana Alexandra von Hohenstein',
          planningStyle: PlanningStyle.list,
        ),
      );
      useStore(store, clock: clock);
      await expectNoOverflowEverywhere(tester, (_) => all());
    });
  });
}
