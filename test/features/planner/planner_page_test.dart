import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/planner/goal_dialog.dart';
import 'package:borrd/features/planner/planner_today.dart';
import 'package:borrd/features/planner/task_dialog.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../diary/helpers.dart' show FailingStore;

final today = Day(2026, 12, 26);

Widget _scroll(Widget child) =>
    SingleChildScrollView(padding: const EdgeInsets.all(14), child: child);

Widget page([Object? args]) => appPage('planner', args: args);

void main() {
  late FakeClock clock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
  });
  tearDown(() => store.close());

  /// Writes as another part of the app would.
  R write<R>(R Function(Batch batch) build) {
    final repos = Repos(store, clock: clock);
    try {
      return repos.commit('test', build);
    } finally {
      repos.dispose();
    }
  }

  Task addTask(
    String title, {
    Day? due,
    String? goalId,
    int minutes = 15,
    DateTime? doneAt,
  }) => write(
    (batch) => batch.save(
      Task(
        id: '',
        title: title,
        due: due,
        goalId: goalId,
        minutes: minutes,
        doneAt: doneAt,
      ),
    ),
  );
  Goal addGoal(String title, {int percent = 0}) => write(
    (batch) => batch.save(Goal(id: '', title: title, percent: percent)),
  );

  List<Task> tasks() => [
    for (final record in store.all('task')) Task.fromRecord(record),
  ];
  List<Goal> goals() => [
    for (final record in store.all('goal')) Goal.fromRecord(record),
  ];

  Future<void> show(WidgetTester tester, [Widget? child]) =>
      pumpAt(tester, child ?? page(), store: store, clock: clock);

  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder undoBar(String text) => find.descendant(
    of: find.byKey(const Key('undo')),
    matching: find.text(text),
  );

  Finder input(String label) => find.descendant(
    of: find.widgetWithText(Field, label),
    matching: find.byType(EditableText),
  );

  testWidgets('says what to do while empty', (tester) async {
    await show(tester);
    expect(find.textContaining('Nothing planned.'), findsOneWidget);
    expect(find.textContaining('No goals yet.'), findsOneWidget);
    expect(find.text('0/0 done'), findsOneWidget);
  });

  testWidgets('adds a task with a day, minutes and a goal', (tester) async {
    final goal = addGoal('Pass the exam');
    await show(tester);
    await press(tester, find.widgetWithText(Btn, 'Task'));
    await press(tester, find.text('Add task'));
    expect(find.text('Write what there is to do.'), findsOneWidget);
    await tester.enterText(input('Task'), ' Problem set ');
    await tester.enterText(input('Minutes'), '0');
    await press(tester, find.text('Add task'));
    expect(find.textContaining('from 1 to 1440'), findsOneWidget);
    await tester.enterText(input('Minutes'), '90');
    await press(tester, find.text('No date'));
    await press(tester, find.text('28'));
    await press(tester, find.byType(SelectInput<String?>));
    await press(tester, find.text('Pass the exam').last);
    await press(tester, find.text('Add task'));
    final task = tasks().single;
    expect(
      (task.title, task.minutes, task.due, task.goalId),
      ('Problem set', 90, Day(2026, 12, 28), goal.id),
    );
    expect(find.text('1 h 30 min · Pass the exam'), findsOneWidget);
    expect(find.text('0 of 1 task done'), findsOneWidget);
    expect(store.history().first.message, 'Added the task "Problem set"');
  });

  testWidgets('the keyboard alone adds a task', (tester) async {
    await show(tester);
    await press(tester, find.widgetWithText(Btn, 'Task'));
    // The first field has the focus already.
    tester.testTextInput.enterText('Read');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tasks().single.title, 'Read');
    expect(find.text('Add task'), findsNothing);
  });

  testWidgets('marks overdue tasks and counts done ones', (tester) async {
    final late = addTask('Late', due: today.addDays(-2));
    addTask('Now', due: today);
    await show(tester);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Thu 24 Dec'), findsOneWidget);
    expect(find.text('1 overdue · 0/2 done'), findsOneWidget);
    await press(tester, find.byType(CheckBox).first);
    expect(tasks().byId(late.id)!.doneAt, isNotNull);
    expect(find.text('1/2 done'), findsOneWidget);
    expect(find.text('Done · Today'), findsOneWidget);
    expect(find.textContaining('Overdue'), findsNothing);
    expect(undoBar('Finished "Late".'), findsOneWidget);
    await press(tester, find.text('Undo'));
    expect(tasks().every((task) => task.doneAt == null), isTrue);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('says when a tick could not be saved, until one is', (
    tester,
  ) async {
    addTask('Read');
    final failing = FailingStore(store);
    await pumpAt(tester, page(), store: failing, clock: clock);
    failing.failing = true;
    await press(tester, find.byType(CheckBox));
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(tasks().single.doneAt, isNull);
    failing.failing = false;
    await press(tester, find.byType(CheckBox));
    expect(find.textContaining('could not be saved'), findsNothing);
    expect(tasks().single.doneAt, isNotNull);
  });

  testWidgets('a deletion that fails keeps the item and says so', (
    tester,
  ) async {
    addTask('Read');
    addGoal('Pass');
    final failing = FailingStore(store);
    await pumpAt(tester, page(), store: failing, clock: clock);
    failing.failing = true;
    for (final name in ['Read', 'Pass']) {
      await press(tester, find.text(name));
      await press(tester, find.text('Delete'));
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      await press(tester, find.bySemanticsLabel('Close the message'));
      expect(find.textContaining('could not be saved'), findsNothing);
    }
    expect((tasks().length, goals().length), (1, 1));
  });

  testWidgets('a dialog that cannot save stays open with its text', (
    tester,
  ) async {
    final failing = FailingStore(store);
    await pumpAt(tester, page(), store: failing, clock: clock);
    failing.failing = true;
    for (final (open, save) in [('Task', 'Add task'), ('Goal', 'Add goal')]) {
      await press(tester, find.widgetWithText(Btn, open));
      await tester.enterText(input(open), 'Precious');
      await press(tester, find.text(save));
      expect(find.textContaining('Your changes are still'), findsOneWidget);
      expect(find.text('Precious'), findsOneWidget);
      await press(tester, find.text('Close'));
      await press(tester, find.text('Discard'));
    }
  });

  testWidgets('edits only what was changed', (tester) async {
    final task = addTask('Read');
    await show(tester);
    await press(tester, find.text('Read'));
    // Another device sets the minutes while the dialog is open.
    write((batch) => batch.save(task.copyWith(minutes: 50), base: task));
    await tester.enterText(input('Task'), 'Read more');
    await press(tester, find.text('Save'));
    expect((tasks().single.title, tasks().single.minutes), ('Read more', 50));
  });

  testWidgets('deletes a task and brings it back', (tester) async {
    final task = addTask('Read', due: today);
    await show(tester);
    await press(tester, find.text('Read'));
    await press(tester, find.text('Delete'));
    expect(tasks(), isEmpty);
    expect(undoBar('Deleted "Read".'), findsOneWidget);
    await press(tester, find.text('Undo'));
    expect(tasks().single, task);
  });

  testWidgets('closing a dialog does not lose what was typed', (tester) async {
    await show(tester);
    await press(tester, find.widgetWithText(Btn, 'Task'));
    await tester.enterText(input('Task'), 'Half a thought');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await press(tester, find.text('Keep editing'));
    expect(find.text('Half a thought'), findsOneWidget);
    await press(tester, find.text('Close'));
    await press(tester, find.text('Discard'));
    expect(find.text('New task'), findsNothing);
    expect(tasks(), isEmpty);
  });

  testWidgets('closing an unchanged dialog asks nothing', (tester) async {
    await show(tester);
    await press(tester, find.widgetWithText(Btn, 'Goal'));
    await press(tester, find.text('Close'));
    expect(find.text('Discard your changes?'), findsNothing);
  });

  testWidgets('sets the progress of a goal by hand', (tester) async {
    await show(tester);
    await press(tester, find.widgetWithText(Btn, 'Goal'));
    await tester.enterText(input('Goal'), 'Read 24 books');
    await tester.enterText(input('Progress in percent'), '101');
    await press(tester, find.text('Add goal'));
    expect(find.textContaining('from 0 to 100'), findsOneWidget);
    await tester.enterText(input('Progress in percent'), '48');
    await tester.pump();
    await press(tester, find.bySemanticsLabel('More progress'));
    await press(tester, find.text('Add goal'));
    expect(goals().single.percent, 53);
    expect(find.text('53%'), findsOneWidget);
  });

  testWidgets('deleting a goal keeps its tasks', (tester) async {
    final goal = addGoal('Pass');
    addTask('Read', goalId: goal.id);
    await show(tester);
    await press(tester, find.text('Pass'));
    await press(tester, find.text('Delete'));
    expect(goals(), isEmpty);
    expect(tasks().single.title, 'Read');
    expect(find.text('15 min'), findsOneWidget);
    expect(
      undoBar('Deleted "Pass". Its tasks are still here.'),
      findsOneWidget,
    );
    // A task of a deleted goal can still be opened.
    await press(tester, find.text('Read'));
    await press(tester, find.text('Close'));
    await press(tester, find.text('Undo'));
    expect(find.text('0 of 1 task done'), findsOneWidget);
  });

  testWidgets('a task of a deleted goal shows no goal, and keeps the link', (
    tester,
  ) async {
    final goal = addGoal('Pass');
    addGoal('Other');
    final task = addTask('Read', goalId: goal.id);
    write((batch) => batch.delete(goal));
    await show(tester);
    await press(tester, find.text('Read'));
    expect(find.text('No goal'), findsOneWidget);
    await tester.enterText(input('Task'), 'Read more');
    await press(tester, find.text('Save'));
    expect(tasks().single.title, 'Read more');
    expect(tasks().single.goalId, task.goalId);
  });

  testWidgets('opens the item it is given', (tester) async {
    final task = addTask('Read');
    final goal = addGoal('Pass');
    await show(tester, page(task));
    await tester.pumpAndSettle();
    expect(find.text('Edit task'), findsOneWidget);
    await show(tester, page(goal));
    await tester.pumpAndSettle();
    expect(find.text('Edit goal'), findsOneWidget);
    write((batch) => batch.delete(task));
    await show(tester, page(task));
    await tester.pumpAndSettle();
    expect(find.text('That task was deleted.'), findsOneWidget);
  });

  testWidgets('shows long lists in parts', (tester) async {
    write((batch) {
      for (var i = 0; i < 30; i++) {
        batch.save(Task(id: '', title: 'Task $i'));
      }
    });
    await show(tester);
    expect(find.byType(CheckRow), findsNWidgets(25));
    await press(tester, find.text('Show all 30'));
    expect(find.byType(CheckRow), findsNWidgets(30));
  });

  testWidgets('the Today block ticks tasks off', (tester) async {
    addTask('Now', due: today);
    addTask('Next week', due: today.addDays(7));
    await show(tester, _scroll(const PlanBlock()));
    expect(find.text('0/1 done'), findsOneWidget);
    expect(find.text('Next week'), findsNothing);
    await press(tester, find.byType(CheckBox));
    expect(find.text('1/1 done'), findsOneWidget);
    // The next day it is gone.
    clock.advance(const Duration(days: 1));
    await show(tester, _scroll(const PlanBlock()));
    expect(find.text('No tasks planned.'), findsOneWidget);
  });

  testWidgets('search finds tasks, goals and actions', (tester) async {
    addTask('Pay the café', due: today.addDays(-1));
    addGoal('Fewer cafés', percent: 20);
    await show(tester, const SizedBox());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Navigator)),
    );
    List<(String, String?)> search(String query) {
      final sub = container.listen(searchProvider(query), (_, _) {});
      addTearDown(sub.close);
      return [
        for (final hit in sub.read())
          if (hit.pageId == 'planner') (hit.title, hit.sub),
      ];
    }

    expect(search('cafe'), [
      ('Pay the café', 'Overdue · Yesterday'),
      ('Fewer cafés', '20%'),
    ]);
    expect(search(''), [('New task', null), ('New goal', null)]);
  });

  group('Fits', () {
    final long = 'Finish the laboratory report about Thermodynamics '.padRight(
      90,
      'x',
    );

    void fill() {
      final goal = addGoal(long, percent: 100);
      addGoal('$long 2', percent: 38);
      for (var i = -3; i < 5; i++) {
        addTask(
          long,
          due: today.addDays(i * 200),
          goalId: goal.id,
          minutes: 95,
          doneAt: i > 2 ? testTime : null,
        );
      }
      useStore(store, clock: clock);
    }

    testWidgets('empty', (tester) async {
      await expectNoOverflowEverywhere(tester, (_) => page());
      await expectNoOverflowEverywhere(
        tester,
        (_) => _scroll(const PlanBlock()),
      );
    });

    testWidgets('page and block', (tester) async {
      fill();
      await expectNoOverflowEverywhere(tester, (_) => page());
      await expectNoOverflowEverywhere(
        tester,
        (_) => _scroll(const PlanBlock()),
      );
    });

    testWidgets('dialogs', (tester) async {
      fill();
      for (final open in [
        (BuildContext context) => editTask(context, tasks().first),
        (BuildContext context) => editGoal(context, goals().first),
        (BuildContext context) =>
            editTask(context, const Task(id: '', title: '')),
      ]) {
        await expectNoOverflowEverywhere(tester, (_) => _Opened(open: open));
      }
    });
  });
}

/// Opens a dialog as soon as it is shown.
class _Opened extends StatefulWidget {
  const _Opened({required this.open});

  final void Function(BuildContext) open;

  @override
  State<_Opened> createState() => _OpenedState();
}

class _OpenedState extends State<_Opened> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open(context));
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
