import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/gym/day_dialog.dart';
import 'package:borrd/features/gym/gym_page.dart';
import 'package:borrd/features/gym/gym_today.dart';
import 'package:borrd/features/gym/session_dialog.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

void main() {
  late Store store;
  late Repos repos;
  final clock = testClock();
  final today = Day(2026, 12, 26); // Saturday, weekday 5.

  setUp(() {
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
  });
  tearDown(() {
    repos.dispose();
    store.close();
  });

  List<GymSession> sessions() => repos.of(RecordTypes.gymSession).all();
  GymDay? day(int k) => repos.of(RecordTypes.gymDay).get('gym:$k');
  void saveDay(int k, String name, [List<Exercise>? exercises]) => repos
      .of(RecordTypes.gymDay)
      .save(
        GymDay(
          day: k,
          name: name,
          exercises:
              exercises ??
              const [Exercise(name: 'Bench press', sets: 4, reps: 8, kg: 60)],
        ),
        message: 'seed',
      );
  void saveSession(Day d, double kg, {String name = 'Push'}) => repos
      .of(RecordTypes.gymSession)
      .save(
        GymSession(
          id: '',
          at: d.at(18),
          name: name,
          exercises: [Exercise(name: 'Bench press', sets: 4, reps: 8, kg: kg)],
        ),
        message: 'seed',
      );

  Future<void> pump(WidgetTester tester, {Size size = desktop}) =>
      pumpGym(tester, store, clock, const GymPage(), size: size);

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    final finder = find.byWidgetPredicate(
      (w) => w is IconBtn && w.label == label,
    );
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder input(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Field && w.label == label),
    matching: find.byType(TextField),
  );

  testWidgets('a new install says what to do', (tester) async {
    await pump(tester);
    expect(
      find.text('No sessions logged yet. Log one to start comparing.'),
      findsOneWidget,
    );
    expect(find.text('Rest day'), findsNWidgets(7));
    expect(find.text('0 training days a week'), findsOneWidget);
  });

  testWidgets('a session is prefilled from today and takes a comma', (
    tester,
  ) async {
    saveDay(5, 'Push');
    await pump(tester);
    await tapText(tester, 'Log session');
    expect(find.text('Bench press'), findsWidgets);
    await tester.enterText(input('kg'), '62,5');
    await tapText(tester, 'Save session');
    expect(sessions().single.name, 'Push');
    expect(sessions().single.exercises.single.kg, 62.5);
    expect(day(5)!.exercises.single.kg, 60);

    // A later change of the program leaves the logged session alone.
    saveDay(5, 'Legs', const [Exercise(name: 'Squat', sets: 1, reps: 1)]);
    expect(sessions().single.exercises.single.name, 'Bench press');
  });

  testWidgets('wrong input is refused with a reason', (tester) async {
    saveDay(5, 'Push');
    await pump(tester);
    await tapText(tester, 'Log session');
    await tester.enterText(input('kg'), 'heavy');
    await tapText(tester, 'Save session');
    expect(find.textContaining('Weight must be'), findsOneWidget);
    expect(sessions(), isEmpty);
  });

  testWidgets('typed input survives closing the log dialog', (tester) async {
    saveDay(5, 'Push');
    await pump(tester);
    await tapText(tester, 'Log session');
    await tester.enterText(input('kg'), '65');
    await tapText(tester, 'Close');
    expect(find.text('You have a session that is not saved.'), findsOneWidget);
    await tapText(tester, 'Continue');
    expect(find.text('65'), findsOneWidget);
    await tapText(tester, 'Save session');
    expect(sessions().single.exercises.single.kg, 65);
    expect(find.text('You have a session that is not saved.'), findsNothing);
  });

  testWidgets('another program replaces typed input only after asking', (
    tester,
  ) async {
    saveDay(5, 'Push');
    saveDay(0, 'Legs', const [Exercise(name: 'Squat', sets: 4, reps: 6)]);
    await pump(tester);
    await tapText(tester, 'Log session');
    await tester.enterText(input('kg'), '65');
    for (var pick = 0; pick < 2; pick++) {
      await tester.tap(find.byType(SelectInput<int>));
      await tester.pumpAndSettle();
      await tapText(tester, 'Legs (Monday)');
      expect(find.text('Replace what you typed?'), findsOneWidget);
      expect(find.text('65'), findsOneWidget);
    }
    await tapText(tester, 'Replace');
    expect(find.text('Squat'), findsOneWidget);
    expect(find.text('65'), findsNothing);
  });

  testWidgets('an earlier day is filled from its own program', (tester) async {
    saveDay(5, 'Push');
    saveDay(4, 'Legs', const [Exercise(name: 'Squat', sets: 4, reps: 6)]);
    await pump(tester);
    await tapText(tester, 'Log session');
    await tapLabel(tester, 'Previous day');
    await tapText(tester, 'Save session');
    expect(sessions().single.name, 'Legs');
    expect(Day.of(sessions().single.at), today.addDays(-1));
  });

  testWidgets('the week starts on the day set', (tester) async {
    repos
        .of(RecordTypes.settings)
        .save(
          const Settings().copyWith(weekStart: WeekStart.sunday),
          message: 'seed',
        );
    await pump(tester, size: phone);
    expect(
      tester.getTopLeft(find.text('Sunday')).dy,
      lessThan(tester.getTopLeft(find.text('Monday')).dy),
    );
  });

  testWidgets('days swap in one commit', (tester) async {
    saveDay(0, 'Push');
    saveDay(1, 'Pull', const [Exercise(name: 'Row', sets: 3, reps: 10)]);
    await pump(tester);
    await tapText(tester, 'Edit program');
    final before = store.history().length;
    await tapLabel(tester, 'Move Push to Tuesday');
    expect(store.history().length, before + 1);
    expect(day(0)!.name, 'Pull');
    expect(day(1)!.name, 'Push');
    expect(day(1)!.exercises.single.name, 'Bench press');
  });

  testWidgets('a rest day keeps no exercises and can be undone', (
    tester,
  ) async {
    saveDay(0, 'Push');
    await pumpGymPage(tester, store, clock);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Make rest day');
    expect(day(0)!.exercises, isEmpty);
    expect(day(0)!.name, '');
    await tapText(tester, 'Undo');
    expect(day(0)!.name, 'Push');
    expect(day(0)!.exercises.single.kg, 60);
  });

  testWidgets('a day is edited in a dialog and keeps unsaved text', (
    tester,
  ) async {
    await pump(tester);
    await tapText(tester, 'Edit program');
    await tester.tap(find.text('Make training day').first);
    await tester.pumpAndSettle();
    await tester.enterText(input('Workout type'), 'Legs');
    await tester.enterText(input('Exercise'), 'Squat');
    await tester.enterText(input('Sets'), '4');
    await tester.enterText(input('Reps'), '6');
    await tapText(tester, 'Close');
    expect(day(0), isNull);
    await tapText(tester, 'Continue');
    expect(find.text('Squat'), findsOneWidget);
    await tapText(tester, 'Save day');
    expect(day(0)!.name, 'Legs');
    expect(day(0)!.exercises.single.name, 'Squat');
  });

  testWidgets('a damaged day record does not stand in for a weekday', (
    tester,
  ) async {
    store.commit('damaged', [
      Change.set(GymDay.typeName, 'gym:9', {
        'day': 0,
        'name': 'Ghost',
        'exercises': [const Exercise(name: 'Boo').toJson()],
      }),
    ]);
    await pump(tester);
    expect(find.text('Ghost'), findsNothing);
  });

  testWidgets('compares with the previous session or four weeks ago', (
    tester,
  ) async {
    saveSession(today.addDays(-28), 50);
    saveSession(today.addDays(-7), 57.5);
    saveSession(today, 60);
    await pump(tester);
    expect(find.text('+2.5 kg'), findsOneWidget);
    await tapText(tester, '4 weeks ago');
    expect(find.text('+10 kg'), findsOneWidget);
  });

  testWidgets('says so when there is nothing to compare with', (tester) async {
    saveSession(today, 60);
    await pump(tester);
    expect(
      find.text('There is no earlier Push session to compare with yet.'),
      findsOneWidget,
    );
  });

  testWidgets('a deleted session comes back with Undo', (tester) async {
    saveSession(today, 60);
    await pumpGymPage(tester, store, clock);
    expect(find.textContaining('1,920 kg'), findsWidgets);
    await tapText(tester, 'Sat 26 Dec 2026 · 1,920 kg');
    await tapText(tester, 'Delete session');
    expect(sessions(), isEmpty);
    await tapText(tester, 'Undo');
    expect(sessions(), hasLength(1));
  });

  testWidgets('the program and sessions survive a restart', (tester) async {
    saveDay(0, 'Push');
    saveSession(today, 60);
    await pump(tester);
    await pump(tester);
    expect(find.textContaining('1 logged'), findsOneWidget);
    expect(find.text('1 training day a week'), findsOneWidget);
  });

  group('fits', () {
    final long = 'Very long awkward exercise name ' * 3;

    void fill() {
      for (var k = 0; k < 7; k++) {
        saveDay(k, long, [
          for (var i = 0; i < 6; i++)
            Exercise(name: long, sets: 99, reps: 999, kg: 1234.75),
        ]);
      }
      for (var i = 0; i < 12; i++) {
        saveSession(today.addDays(-i * 7), 1234.5 + i, name: long);
      }
    }

    for (final filled in [false, true]) {
      final name = filled ? 'with long content' : 'when empty';
      testWidgets('page $name', (tester) async {
        if (filled) fill();
        await expectNoOverflowEverywhere(
          tester,
          (_) => scoped(store, clock, const GymPage()),
        );
      });
      testWidgets('today block $name', (tester) async {
        if (filled) fill();
        await expectNoOverflowEverywhere(
          tester,
          (_) => scoped(store, clock, const GymTodayBlock()),
        );
      });
      testWidgets('dialogs $name', (tester) async {
        if (filled) fill();
        await expectNoOverflowEverywhere(
          tester,
          (_) => scoped(store, clock, const SessionForm()),
        );
        await expectNoOverflowEverywhere(
          tester,
          (_) => scoped(store, clock, const DayForm(weekday: 5)),
        );
      });
    }
  });
}
