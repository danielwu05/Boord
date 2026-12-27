import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/habits/habit_data.dart';
import 'package:borrd/features/habits/habit_dialog.dart';
import 'package:borrd/features/habits/habit_grid.dart';
import 'package:borrd/features/habits/habits_page.dart';
import 'package:borrd/features/habits/habits_today.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../data/store_helpers.dart' show sync;
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../diary/helpers.dart' show FailingStore;

const _long =
    'Practise the violin sonata in G minor slowly with a metronome before '
    'breakfast on every day';

void main() {
  late Store store;
  late Repos repos;
  late FakeClock clock;
  final today = Day.of(testTime);

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
    useStore(store, clock: clock);
    addTearDown(store.close);
    addTearDown(repos.dispose);
  });

  List<Habit> habits() => repos.of(RecordTypes.habit).all();
  List<String> names() => [for (final h in habits()) h.name];
  Habit add(String name, [List<int> daysAgo = const []]) {
    addHabit(repos, name);
    final habit = habits().last;
    for (final ago in daysAgo) {
      tickHabit(
        repos,
        habit,
        today.addDays(-ago),
        done: true,
        today: today,
        dayText: '',
      );
    }
    return habit;
  }

  bool done(Habit habit, Day day) =>
      repos
          .of(RecordTypes.habitCheck)
          .get(HabitCheck.idFor(habit.id, day))
          ?.done ??
      false;
  Widget page() => appPage('habits');
  Future<void> show(WidgetTester tester, [Size size = phone]) =>
      pumpAt(tester, page(), size: size);
  Finder labelled(String text) => find.bySemanticsLabel(text);

  testWidgets('a failed save is said everywhere', (tester) async {
    add('Run');
    add('Read');
    final broken = FailingStore(store);
    Future<void> fails(Widget page, Finder what) async {
      broken.failing = false;
      await pumpAt(tester, page, store: broken, clock: clock);
      await tester.pumpAndSettle();
      broken.failing = true;
      await tester.ensureVisible(what);
      await tester.tap(what);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('disk full'), findsOneWidget);
    }

    await fails(const HabitsToday(), find.text('Run'));
    await fails(
      const SingleChildScrollView(child: HabitsPage()),
      find.bySemanticsLabel(RegExp('^Run, .*26 Dec')).first,
    );
    await fails(const ReorderHabits(), find.bySemanticsLabel('Move Run down'));
    final name = TextEditingController(text: 'Run');
    addTearDown(name.dispose);
    await fails(
      HabitForm(habit: habits().first, name: name),
      find.text('Delete habit'),
    );
    expect(names(), ['Run', 'Read']);
  });

  testWidgets('adds the first habit', (tester) async {
    await show(tester);
    expect(
      find.text('No habits yet. Add one to start a streak.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Habit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add habit'));
    await tester.pump();
    expect(find.text('Write a name.'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), ' Read ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(names(), ['Read']);
    expect(find.text('Read'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('ticks today and past days, and counts the streak', (
    tester,
  ) async {
    final habit = add('Read', [2]);
    await show(tester);
    expect(find.text('0 d'), findsOneWidget);
    await tester.tap(labelled('Read, Fri 25 Dec'));
    await tester.pump();
    expect(find.text('2 d'), findsOneWidget);
    await tester.tap(labelled('Read, Sat 26 Dec'));
    await tester.pump();
    expect(find.text('3 d'), findsOneWidget);
    expect(store.history().first.message, 'Ticked "Read" for Sat 26 Dec');

    // After a restart they are still there.
    await show(tester);
    expect(find.text('3 d'), findsOneWidget);
    await tester.tap(labelled('Read, Sat 26 Dec'));
    await tester.pump();
    expect(done(habit, today), isFalse);
    expect(find.text('2 d'), findsOneWidget);
  });

  testWidgets('shows the days that fit and none after today', (tester) async {
    add('Read');
    for (final (size, count) in [(phone, 7), (tablet, 15), (desktop, 29)]) {
      await show(tester, size);
      expect(find.bySemanticsLabel(RegExp('^Read, ')), findsNWidgets(count));
      expect(labelled('Read, Sun 27 Dec'), findsNothing);
      expect(
        tester.getSize(labelled('Read, Sat 26 Dec')).shortestSide,
        greaterThanOrEqualTo(36),
      );
    }
  });

  testWidgets('never needs scrolling sideways, at any width', (tester) async {
    add('Read');
    for (var width = 1001.0; width < 1500; width += 37) {
      await pumpAt(tester, const Shell(), size: Size(width, 800));
      goTo(tester.element(find.byType(Shell)), 'habits');
      await tester.pumpAndSettle();
      final ticks = find.bySemanticsLabel(RegExp('^Read, '));
      expect(ticks.evaluate().length, inInclusiveRange(7, 30));
      expect(tester.getSize(ticks.first).width, greaterThanOrEqualTo(36));
      expect(tester.getRect(ticks.first).left, greaterThan(220));
      expect(tester.getRect(ticks.last).right, lessThan(width));
      expect(labelled('Read, Sat 26 Dec'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final scroll in tester.widgetList<Scrollable>(
        find.descendant(
          of: find.byType(HabitGrid),
          matching: find.byType(Scrollable),
        ),
      )) {
        expect(scroll.axis, Axis.vertical);
      }
    }
  });

  test('a day after today cannot be ticked', () {
    final habit = add('Read', [-1]);
    expect(done(habit, today.addDays(1)), isFalse);
  });

  testWidgets('ticks with the keyboard', (tester) async {
    final habit = add('Read');
    await show(tester);
    // Add button, name, then the seven days.
    for (var i = 0; i < 9; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(done(habit, today), isTrue);
  });

  testWidgets('renames, and asks before a typed name is lost', (tester) async {
    add('Read');
    await show(tester);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Read more');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard the name you typed?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(names(), ['Read more']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('deleting a habit with history asks first', (tester) async {
    add('Read', [0, 1]);
    await show(tester);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete habit'));
    await tester.pumpAndSettle();
    expect(
      find.text('Its history of 2 days is deleted with it.'),
      findsOneWidget,
    );
    expect(names(), ['Read']);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(names(), isEmpty);
    expect(repos.of(RecordTypes.habitCheck).all(), isEmpty);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(names(), ['Read']);
    expect(repos.of(RecordTypes.habitCheck).all(), hasLength(2));
    expect(store.history().first.message, 'Restored the habit "Read"');
    expect(store.history().first.ops.map((op) => op.type).toSet(), {
      'habit',
      'check',
    });
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('undo restores a habit as it was just before deleting', (
    tester,
  ) async {
    final habit = add('Read');
    await show(tester);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    repos
        .of(RecordTypes.habit)
        .save(habit.copyWith(name: 'Read more'), message: 'elsewhere');
    await tester.tap(find.text('Delete habit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(names(), ['Read more']);
    await tester.pump(const Duration(seconds: 1));
  });

  test('undo leaves a habit that returned meanwhile, and adds its ticks', () {
    final habit = add('Read', [0, 1]);
    final checks = deleteHabit(repos, habit);
    repos
        .of(RecordTypes.habit)
        .save(habit.copyWith(name: 'Read more'), message: 'elsewhere');
    tickHabit(repos, habit, today, done: false, today: today, dayText: '');
    restoreHabit(repos, habit, checks);
    expect(names(), ['Read more']);
    expect(done(habit, today), isFalse);
    expect(done(habit, today.addDays(-1)), isTrue);
  });

  testWidgets('saving a habit deleted elsewhere does not bring it back', (
    tester,
  ) async {
    final habit = add('Read');
    await show(tester);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Read more');
    repos.of(RecordTypes.habit).delete(habit.id, message: 'elsewhere');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(names(), isEmpty);
    expect(find.textContaining('This habit was deleted'), findsOneWidget);
    expect(find.text('Read more'), findsOneWidget);
  });

  testWidgets('midnight passes with the page open', (tester) async {
    add('Read', [0]);
    await show(tester);
    expect(labelled('Read, Sun 27 Dec'), findsNothing);
    clock.advance(const Duration(hours: 14, minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(labelled('Read, Sun 27 Dec'), findsOneWidget);
    expect(find.text('1 d'), findsOneWidget);
    await tester.tap(labelled('Read, Sun 27 Dec'));
    await tester.pump();
    expect(find.text('2 d'), findsOneWidget);
  });

  testWidgets('a day ticked on two devices counts once', (tester) async {
    final habit = add('Read');
    final other = Store.memory(clock: clock, device: 'b');
    final there = Repos(other, clock: clock);
    addTearDown(other.close);
    addTearDown(there.dispose);
    sync(store, other);
    for (final on in [repos, there]) {
      tickHabit(on, habit, today, done: true, today: today, dayText: '');
    }
    sync(store, other);
    expect(repos.of(RecordTypes.habitCheck).all(), hasLength(1));
    expect(done(habit, today), isTrue);
    expect(store.conflicts(), isEmpty);
    await show(tester);
    expect(find.text('1 d'), findsOneWidget);
  });

  testWidgets('deleting an unused habit offers undo', (tester) async {
    add('Read');
    await show(tester);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete habit'));
    await tester.pumpAndSettle();
    expect(names(), isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(names(), ['Read']);
    expect(find.text('Undo'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('reorders with buttons and by dragging', (tester) async {
    for (final name in ['A', 'B', 'C']) {
      add(name);
    }
    await show(tester);
    await tester.tap(find.text('Reorder'));
    await tester.pumpAndSettle();
    await tester.tap(labelled('Move C up'));
    await tester.pumpAndSettle();
    expect(names(), ['A', 'C', 'B']);

    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_indicator).first),
    );
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(names(), ['C', 'B', 'A']);
  });

  testWidgets('today shows and ticks the first habits', (tester) async {
    for (var i = 1; i <= 8; i++) {
      add('Habit $i', [1]);
    }
    await pumpAt(tester, const SingleChildScrollView(child: HabitsToday()));
    expect(find.text('0/8'), findsOneWidget);
    expect(find.text('+ 2 more'), findsOneWidget);
    await tester.tap(find.text('Habit 1'));
    await tester.pump();
    expect(find.text('1/8'), findsOneWidget);
    expect(find.text('2 d'), findsOneWidget);
  });

  testWidgets('everything fits, empty and full', (tester) async {
    Widget today() => const SingleChildScrollView(child: HabitsToday());
    await expectNoOverflowEverywhere(tester, (_) => page());
    await expectNoOverflowEverywhere(tester, (_) => today());
    for (var i = 0; i < 8; i++) {
      add(i.isEven ? _long : 'Run', [for (var d = 0; d < 40; d++) d]);
    }
    await expectNoOverflowEverywhere(tester, (_) => page());
    await expectNoOverflowEverywhere(tester, (_) => today());
    final name = TextEditingController(text: _long);
    addTearDown(name.dispose);
    await expectNoOverflowEverywhere(
      tester,
      (_) => SingleChildScrollView(
        child: Column(
          children: [
            HabitForm(habit: habits().first, name: name),
            const ReorderHabits(),
          ],
        ),
      ),
    );
  });
}
