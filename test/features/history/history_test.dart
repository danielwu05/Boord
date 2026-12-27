import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/history/history_feed.dart';
import 'package:borrd/features/history/history_page.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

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

  Task addTask(String title, {Day? due}) => repos
      .of(RecordTypes.task)
      .save(
        Task(id: '', title: title, due: due),
        message: 'Added the task "$title"',
      );

  Future<ProviderContainer> show(WidgetTester tester) async {
    await pumpAt(tester, const HistoryPage(), store: store, clock: clock);
    return ProviderScope.containerOf(tester.element(find.byType(HistoryPage)));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('says what to expect while it is empty', (tester) async {
    await show(tester);
    expect(find.textContaining('No changes yet'), findsOneWidget);
    await tap(tester, find.text('Gym'));
    expect(find.textContaining('No changes of this kind'), findsOneWidget);
  });

  testWidgets('groups changes by day, newest first', (tester) async {
    clock.current = DateTime(2025, 12, 1, 9);
    addTask('Old');
    clock.current = DateTime(2026, 12, 25, 23, 59);
    addTask('Late');
    clock.current = DateTime(2026, 12, 26, 0, 1);
    addTask('Early');
    clock.current = testTime;
    await show(tester);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      'Today, Saturday 26 December',
      'Added the task "Early"',
      'Yesterday, Friday 25 December',
      'Added the task "Late"',
      'Monday 1 December 2025',
      'Added the task "Old"',
    ].map(y).toList();
    expect(order, [...order]..sort());
    expect(find.text('00:01'), findsOneWidget);
  });

  testWidgets('new changes appear while it is open', (tester) async {
    addTask('One');
    await show(tester);
    addTask('Two');
    await tester.pumpAndSettle();
    expect(find.text('Added the task "Two"'), findsOneWidget);
    expect(find.text('Added the task "One"'), findsOneWidget);
  });

  testWidgets('filters by kind', (tester) async {
    addTask('Read');
    repos
        .of(RecordTypes.habit)
        .save(
          const Habit(id: '', name: 'Run'),
          message: 'Added a habit',
        );
    await show(tester);
    await tap(tester, find.text('Habits'));
    expect(find.text('Added a habit'), findsOneWidget);
    expect(find.text('Added the task "Read"'), findsNothing);
    await tap(tester, find.text('Everything'));
    expect(find.text('Added the task "Read"'), findsOneWidget);
  });

  group('the feed', () {
    List<String> messages(HistoryFeed feed) => [
      for (final line in feed.lines)
        if (line is CommitLine) line.commit.message,
    ];

    test('reads page by page, each commit once, also when more arrive', () {
      final tasks = repos.of(RecordTypes.task);
      final goals = repos.of(RecordTypes.goal);
      for (var i = 0; i < 260; i++) {
        repos.commit('$i', (batch) {
          if (i.isEven) batch.save(Task(id: '', title: '$i'));
          if (i % 3 == 0) batch.save(Goal(id: '', title: '$i'));
          if (i.isOdd && i % 3 != 0) batch.save(Habit(id: '', name: '$i'));
        });
      }
      final all = HistoryFeed(store);
      final some = HistoryFeed(store, types: ['task', 'goal']);
      addTearDown(all.dispose);
      addTearDown(some.dispose);
      expect(messages(all), hasLength(HistoryFeed.pageSize));
      expect(all.atEnd, isFalse);
      return Future(() async {
        tasks.save(
          const Task(id: '', title: 'x'),
          message: 'new 1',
        );
        goals.save(
          const Goal(id: '', title: 'x'),
          message: 'new 2',
        );
        await Future<void>.delayed(Duration.zero);
        for (final feed in [all, some]) {
          while (!feed.atEnd) {
            feed.loadMore();
          }
        }
        expect(messages(all), [
          'new 2',
          'new 1',
          for (var i = 259; i >= 0; i--) '$i',
        ]);
        expect(messages(some), [
          'new 2',
          'new 1',
          for (var i = 259; i >= 0; i--)
            if (i.isEven || i % 3 == 0) '$i',
        ]);
      });
    });

    test('starts again when more arrived than one page', () async {
      addTask('first');
      final feed = HistoryFeed(store);
      addTearDown(feed.dispose);
      for (var i = 0; i < 150; i++) {
        addTask('$i');
      }
      await Future<void>.delayed(Duration.zero);
      while (!feed.atEnd) {
        feed.loadMore();
      }
      expect(messages(feed).toSet(), hasLength(151));
      expect(messages(feed), hasLength(151));
    });
  });

  testWidgets('scrolling reaches the oldest change', (tester) async {
    for (var i = 0; i < 250; i++) {
      addTask('$i');
    }
    await show(tester);
    final last = find.text('Added the task "0"');
    await tester.scrollUntilVisible(last, 600, maxScrolls: 200);
    expect(last, findsOneWidget);
  });

  group('the details', () {
    testWidgets('show each field before and after', (tester) async {
      final task = addTask('Read', due: Day(2026, 12, 27));
      repos
          .of(RecordTypes.task)
          .save(
            task.copyWith(title: 'Read chapter 3', due: null, minutes: 45),
            message: 'Changed a task',
          );
      await show(tester);
      await tap(tester, find.text('Changed a task'));
      expect(find.text('Task changed'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Read chapter 3'), findsNWidgets(2));
      expect(find.text('Sunday 27 December 2026'), findsOneWidget);
      expect(find.text('Nothing'), findsOneWidget);
      expect(find.text('15 min'), findsOneWidget);
      expect(find.text('45 min'), findsOneWidget);
    });

    testWidgets('of something new leave out what is empty', (tester) async {
      addTask('Read');
      await show(tester);
      await tap(tester, find.text('Added the task "Read"'));
      expect(find.text('Task added'), findsOneWidget);
      expect(find.text('Before'), findsNothing);
      expect(find.text('Nothing'), findsNothing);
      expect(find.text('Goal'), findsNothing);
    });

    testWidgets('name what ids lead to, also when it is deleted', (
      tester,
    ) async {
      final goal = repos
          .of(RecordTypes.goal)
          .save(
            const Goal(id: '', title: 'Pass physics'),
            message: 'g',
          );
      repos.of(RecordTypes.goal).delete(goal.id, message: 'd');
      repos
          .of(RecordTypes.task)
          .save(
            Task(id: '', title: 'Read', goalId: goal.id),
            message: 'Added a task',
          );
      await show(tester);
      await tap(tester, find.text('Added a task'));
      expect(find.text('Pass physics'), findsOneWidget);
    });
  });

  group('restoring', () {
    testWidgets('asks first, writes a new change and erases nothing', (
      tester,
    ) async {
      final task = addTask('Read');
      repos
          .of(RecordTypes.task)
          .save(task.copyWith(title: 'Skip'), message: 'Changed a task');
      final before = store.history();
      final container = await show(tester);
      container.read(tasksProvider);
      await tap(tester, find.text('Added the task "Read"'));
      await tap(tester, find.text('Restore this version'));
      expect(find.textContaining('Nothing is erased'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(store.history(), hasLength(2));

      await tap(tester, find.text('Restore this version'));
      await tap(tester, find.text('Restore'));
      expect(find.textContaining('Restored. It is now'), findsOneWidget);
      expect(container.read(tasksProvider).single.title, 'Read');
      expect(
        [for (final c in store.history().skip(1)) c.id],
        [for (final c in before) c.id],
      );
      await tap(tester, find.text('Close'));
      expect(find.text('Restored: Added the task "Read"'), findsOneWidget);
    });

    testWidgets('says so when nothing had to change', (tester) async {
      addTask('Read');
      await show(tester);
      await tap(tester, find.text('Added the task "Read"'));
      await tap(tester, find.text('Restore this version'));
      await tap(tester, find.text('Restore'));
      expect(find.textContaining('already is as it was'), findsOneWidget);
      expect(store.history(), hasLength(1));
    });

    testWidgets('brings a deleted item back from the version before', (
      tester,
    ) async {
      final task = addTask('Read');
      repos.of(RecordTypes.task).delete(task.id, message: 'Deleted a task');
      await show(tester);
      await tap(tester, find.text('Deleted a task'));
      expect(find.text('Task deleted'), findsOneWidget);
      expect(find.text('Restore this version'), findsNothing);
      await tap(tester, find.text('Version before'));
      await tap(tester, find.text('Restore this version'));
      await tap(tester, find.text('Restore'));
      expect(repos.of(RecordTypes.task).get(task.id)?.title, 'Read');
    });

    testWidgets('reaches each of several deleted items', (tester) async {
      final topic = repos
          .of(RecordTypes.topic)
          .save(
            const Topic(id: '', name: 'Physics'),
            message: 'Added a topic',
          );
      repos
          .of(RecordTypes.flashcard)
          .save(
            Flashcard(id: '', topicId: topic.id, front: 'F?', back: 'ma'),
            message: 'Added a card',
          );
      repos.deleteTopicWithCards(topic.id, message: 'Deleted Physics');
      await show(tester);
      await tap(tester, find.text('Deleted Physics'));
      await tap(tester, find.text('Version before').last);
      expect(find.text('Added a card'), findsWidgets);
    });

    testWidgets('explains calmly that earlier history is missing', (
      tester,
    ) async {
      final other = Store.memory(clock: clock, device: 'other');
      addTearDown(other.close);
      final theirs = Repos(other, clock: clock);
      addTearDown(theirs.dispose);
      final task = theirs
          .of(RecordTypes.task)
          .save(
            const Task(id: '', title: 'Read'),
            message: 'first',
          );
      theirs
          .of(RecordTypes.task)
          .save(task.copyWith(title: 'Read more'), message: 'second');
      final Commit second = other.history(limit: 1).single;
      store.applyRemote([second]);
      await show(tester);
      expect(find.text('On another device'), findsOneWidget);
      await tap(tester, find.text('second'));
      expect(find.text('Not on this device'), findsOneWidget);
      await tap(tester, find.text('Restore this version'));
      await tap(tester, find.text('Restore'));
      expect(
        find.textContaining('earlier changes are not on this device'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(store.history(), hasLength(1));
    });
  });

  group('the diary', () {
    const secret = 'I told nobody about this';
    final entry = DiaryEntry(day: Day(2026, 12, 24), mood: 4, text: secret);

    setUp(() {
      repos
          .of(RecordTypes.diary)
          .save(entry, message: 'Wrote in the diary for 24 December');
      repos
          .of(RecordTypes.inboxItem)
          .save(
            const InboxItem(id: '', text: secret, kind: CaptureKind.diary),
            message: 'Captured something in the inbox',
          );
    });

    void previews(bool on) => repos
        .of(RecordTypes.settings)
        .save(
          const Settings().copyWith(diaryPreviews: on),
          message: 'Changed the previews',
        );

    testWidgets('keeps its text to itself unless previews are on', (
      tester,
    ) async {
      await show(tester);
      for (final message in [
        'Wrote in the diary for 24 December',
        'Captured something in the inbox',
      ]) {
        await tap(tester, find.text(message));
        expect(find.textContaining(secret), findsNothing);
        expect(find.textContaining('Diary text is hidden'), findsOneWidget);
        expect(find.text('Restore this version'), findsOneWidget);
        await tap(tester, find.text('Close'));
      }
      previews(true);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Wrote in the diary for 24 December'));
      expect(find.text(secret), findsOneWidget);
    });

    testWidgets('shows nothing but that it changed while it is locked', (
      tester,
    ) async {
      previews(true);
      final container = await show(tester);
      await tap(tester, find.text('Diary'));
      await tap(tester, find.text('Wrote in the diary for 24 December'));
      expect(find.text(secret), findsOneWidget);

      // Locks while the details are open.
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.textContaining(secret), findsNothing);
      expect(find.textContaining('24 December'), findsNothing);
      expect(find.textContaining('4 of 5'), findsNothing);
      expect(find.text('Restore this version'), findsNothing);
      expect(find.textContaining('Unlock the diary'), findsOneWidget);
      await tap(tester, find.text('Close'));
      expect(find.text('Diary'), findsNothing);
      expect(find.text('Changed the diary'), findsNWidgets(2));
    });

    group('with a note that was sorted into it later', () {
      const note = 'SECRET thoughts';
      late InboxItem item;

      setUp(() {
        item = repos
            .of(RecordTypes.inboxItem)
            .save(
              const InboxItem(id: '', text: note),
              message: 'Captured it',
            );
        repos.commit('Sorted it', (batch) {
          batch
            ..save(
              DiaryEntry(day: Day(2026, 12, 25), text: note),
              base: DiaryEntry(day: Day(2026, 12, 25)),
            )
            ..delete(item);
        });
      });

      testWidgets('hides it everywhere while the diary is locked', (
        tester,
      ) async {
        previews(true);
        final container = await show(tester);
        container.read(privateHiddenProvider.notifier).set(true);
        await tester.pumpAndSettle();
        expect(find.text('Captured it'), findsNothing);
        expect(find.text('Sorted it'), findsNothing);
        final rows = find.text('Changed the diary');
        expect(rows, findsNWidgets(4));
        for (var i = 0; i < 4; i++) {
          await tap(tester, rows.at(i));
          expect(find.textContaining('SECRET'), findsNothing);
          expect(find.text('Restore this version'), findsNothing);
          expect(find.text('Version before'), findsNothing);
          expect(find.textContaining('Unlock the diary'), findsOneWidget);
          await tap(tester, find.text('Close'));
        }
      });

      testWidgets('hides its text while previews are off', (tester) async {
        await show(tester);
        for (final message in ['Captured it', 'Sorted it']) {
          await tap(tester, find.text(message));
          expect(find.textContaining('SECRET'), findsNothing);
          expect(find.textContaining('Diary text is hidden'), findsWidgets);
          await tap(tester, find.text('Close'));
        }
      });

      testWidgets('restores it as a diary note, which the inbox can hide', (
        tester,
      ) async {
        await show(tester);
        await tap(tester, find.text('Captured it'));
        await tap(tester, find.text('Restore this version'));
        await tap(tester, find.text('Restore'));
        final back = repos.of(RecordTypes.inboxItem).get(item.id)!;
        expect((back.text, back.kind), (note, CaptureKind.diary));
      });

      testWidgets('restores nothing when it locks during the question', (
        tester,
      ) async {
        final container = await show(tester);
        await tap(tester, find.text('Captured it'));
        await tap(tester, find.text('Restore this version'));
        container.read(privateHiddenProvider.notifier).set(true);
        await tester.pumpAndSettle();
        await tap(tester, find.text('Restore'));
        expect(repos.of(RecordTypes.inboxItem).get(item.id), isNull);
      });
    });

    testWidgets('an item that stopped being a diary note stays hidden', (
      tester,
    ) async {
      final inbox = repos.of(RecordTypes.inboxItem);
      final item = inbox.all().single;
      inbox.save(
        item.copyWith(kind: CaptureKind.note),
        base: item,
        message: 'Changed its kind',
      );
      await show(tester);
      await tap(tester, find.text('Captured something in the inbox'));
      expect(find.textContaining(secret), findsNothing);
    });

    testWidgets('hides fields it does not know while previews are off', (
      tester,
    ) async {
      store.commit('From a newer borrd', [
        const Change.set('diary', 'diary:2026-12-20', {'title': 'My secret'}),
      ]);
      await show(tester);
      await tap(tester, find.text('From a newer borrd'));
      expect(find.text('My secret'), findsNothing);
      expect(find.text('Hidden'), findsOneWidget);
    });

    testWidgets('a deletion whose message quotes it is not shown', (
      tester,
    ) async {
      repos
          .of(RecordTypes.diary)
          .delete(entry.id, message: 'Deleted $secret today');
      await show(tester);
      expect(find.textContaining(secret), findsNothing);
      expect(find.text('Changed the diary'), findsOneWidget);
    });

    testWidgets('a message that quotes it is not shown', (tester) async {
      repos
          .of(RecordTypes.diary)
          .save(entry.copyWith(text: 'Quoted words'), message: 'Quoted words');
      await show(tester);
      expect(find.text('Quoted words'), findsNothing);
      expect(find.text('Changed the diary'), findsOneWidget);
    });
  });

  testWidgets('every kind of record can be shown', (tester) async {
    final day = Day(2026, 12, 26);
    final items = <Model>[
      Task(id: 'a', title: 'T', doneAt: testTime),
      const Goal(id: 'a', title: 'G', percent: 40),
      CalEvent(id: 'a', title: 'E', start: testTime, end: testTime),
      const ScheduleBlock(id: 'a', name: 'S', day: 2, hour: 23, length: 2),
      const InboxItem(id: 'a', text: 'I'),
      const PageLayout(page: 'today', order: ['x'], sizes: {'x': 'L'}),
      const Topic(id: 'a', name: 'P', buildsOn: ['gone']),
      const Flashcard(
        id: 'a',
        topicId: 'a',
        front: 'F',
        back: 'B',
        tags: ['a'],
      ),
      const Tag(id: 'a', name: 'Tag'),
      Review(
        id: 'a',
        itemId: 'a',
        kind: ItemKind.card,
        grade: 3,
        at: testTime,
        answerMs: 4200,
        method: ReviewMethod.card,
      ),
      StudySession(id: 'a', topicId: 'a', minutes: 25, at: testTime),
      DiaryEntry(day: day, mood: 3),
      const Habit(id: 'a', name: 'H'),
      HabitCheck(habitId: 'a', day: day),
      const GymDay(
        day: 0,
        name: 'Push',
        exercises: [Exercise(name: 'Dips')],
      ),
      GymSession(id: 'a', at: testTime, name: 'Push'),
      const Settings().copyWith(birthDate: day, tabs: ['today']),
    ];
    repos.commit('Many things', (batch) => items.forEach(batch.save));
    store.commit('From a newer borrd', [
      const Change.set('future', 'x', {
        'odd': {'a': 1},
      }),
    ]);
    await show(tester);
    await tap(tester, find.text('Many things'));
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('23:00'), findsOneWidget);
    expect(find.text('Monday, Push'), findsOneWidget);
    expect(find.text('Something that is not here any more'), findsOneWidget);
    await tap(tester, find.text('Close'));
    await tap(tester, find.text('From a newer borrd'));
    expect(find.text('Item added'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('fits everywhere', () {
    final long =
        'A very long title that goes on for ninety characters and then a bit '
        'more so that it must wrap Donaudampfschifffahrt';

    testWidgets('empty', (tester) async {
      await expectNoOverflowEverywhere(tester, (_) => const HistoryPage());
    });

    testWidgets('with long titles', (tester) async {
      for (var i = 0; i < 12; i++) {
        addTask('$long $i');
      }
      useStore(store, clock: clock);
      await expectNoOverflowEverywhere(tester, (_) => const HistoryPage());
    });

    testWidgets('the details', (tester) async {
      final task = addTask(long);
      repos
          .of(RecordTypes.task)
          .save(
            task.copyWith(title: '$long again', minutes: 45),
            message: 'Changed the task "$long"',
          );
      useStore(store, clock: clock);
      await expectNoOverflowEverywhere(
        tester,
        (_) => const _Opened('Changed the task'),
      );
    });
  });
}

/// The history with the details of one change open.
class _Opened extends StatefulWidget {
  const _Opened(this.message);

  final String message;

  @override
  State<_Opened> createState() => _OpenedState();
}

class _OpenedState extends State<_Opened> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void visit(Element element) {
        final row = element.widget;
        if (row is ListRow && row.text.startsWith(widget.message)) {
          row.onTap!();
          return;
        }
        element.visitChildren(visit);
      }

      (context as Element).visitChildren(visit);
    });
  }

  @override
  Widget build(BuildContext context) => const HistoryPage();
}
