import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/gym/gym_module.dart';
import 'package:borrd/features/gym/gym_page.dart';
import 'package:borrd/features/gym/gym_today.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../diary/helpers.dart' show FailingStore;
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
  String lastMessage() => store.history().first.message;

  const bench = Exercise(name: 'Bench press', sets: 4, reps: 8, kg: 60);
  void saveDay(
    int k,
    String name, [
    List<Exercise> exercises = const [bench],
  ]) => repos
      .of(RecordTypes.gymDay)
      .save(
        GymDay(day: k, name: name, exercises: exercises),
        message: 'seed',
      );
  GymSession saveSession(
    Day d, {
    String name = 'Push',
    List<Exercise> exercises = const [bench],
  }) => repos
      .of(RecordTypes.gymSession)
      .save(
        GymSession(id: '', at: d.at(18), name: name, exercises: exercises),
        message: 'seed',
      );

  Future<void> pump(
    WidgetTester tester, {
    Widget child = const GymPage(),
    Size size = desktop,
  }) => pumpGym(tester, store, clock, child, size: size);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tap(tester, find.text(text).last);

  Future<void> tapLabel(WidgetTester tester, String label) => tap(
    tester,
    find.byWidgetPredicate((w) => w is IconBtn && w.label == label),
  );

  Finder input(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Field && w.label == label),
    matching: find.byType(TextField),
  );

  testWidgets('a kept day draft saves what it shows after a rest day', (
    tester,
  ) async {
    saveDay(0, 'Push');
    await pump(tester);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Edit');
    await tester.enterText(input('Workout type'), 'Chest');
    await tapText(tester, 'Close');
    await tapText(tester, 'Make rest day');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Save day');
    expect(day(0)!.name, 'Chest');
    expect(day(0)!.exercises, [bench]);
  });

  testWidgets('a draft notice is on the card or row that reopens it', (
    tester,
  ) async {
    saveDay(0, 'Push');
    saveSession(today);
    await pump(tester, size: phone);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Edit');
    await tester.enterText(input('Workout type'), 'Chest');
    await tapText(tester, 'Close');
    final notice = find.text('Not saved.');
    expect(notice, findsOneWidget);
    expect(
      tester.getTopLeft(notice).dy,
      greaterThan(tester.getTopLeft(find.text('Monday')).dy),
    );
    expect(
      tester.getTopLeft(notice).dy,
      lessThan(tester.getTopLeft(find.text('Tuesday')).dy),
    );
    await tapText(tester, 'Discard');
    expect(notice, findsNothing);

    await tapText(tester, 'Sat 26 Dec 2026 · 1,920 kg');
    await tester.enterText(input('kg'), '70');
    await tapText(tester, 'Close');
    expect(
      tester.getTopLeft(notice).dy,
      greaterThan(tester.getTopLeft(find.text('Volume per session')).dy),
    );
    await tapText(tester, 'Continue');
    expect(find.text('70'), findsOneWidget);
  });

  testWidgets('a picked workout stays when the date changes', (tester) async {
    saveDay(5, 'Push');
    saveDay(0, 'Legs', const [Exercise(name: 'Squat', sets: 4, reps: 6)]);
    await pump(tester);
    await tapText(tester, 'Log session');
    await tap(tester, find.byType(SelectInput<int>));
    await tapText(tester, 'Legs (Monday)');
    await tapLabel(tester, 'Previous day');
    await tapText(tester, 'Save session');
    expect(sessions().single.name, 'Legs');
    expect(Day.of(sessions().single.at), today.addDays(-1));
  });

  testWidgets('stepping only the date leaves nothing unsaved', (tester) async {
    saveDay(5, 'Push');
    await pump(tester);
    await tapText(tester, 'Log session');
    await tapLabel(tester, 'Previous day');
    await tapText(tester, 'Close');
    expect(find.textContaining('not saved'), findsNothing);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('the Today block compares or says there is nothing', (
    tester,
  ) async {
    await pump(tester, child: const GymTodayBlock());
    expect(find.text('No gym sessions logged yet.'), findsOneWidget);
    final many = [
      for (var i = 0; i < 5; i++)
        Exercise(name: 'Lift $i', sets: 3, reps: 8, kg: 20),
    ];
    saveSession(today.addDays(-7), exercises: many);
    saveSession(today, exercises: [for (final e in many) e.copyWith(kg: 25)]);
    await pump(tester, child: const GymTodayBlock());
    expect(find.text('+5 kg'), findsNWidgets(3));
    expect(find.text('+ 2 more'), findsOneWidget);
  });

  testWidgets('bodyweight compares sets and reps, accent only for more', (
    tester,
  ) async {
    saveSession(
      today.addDays(-7),
      exercises: const [
        Exercise(name: 'Dips', sets: 3, reps: 12),
        Exercise(name: 'Pull-ups', sets: 4, reps: 8),
      ],
    );
    saveSession(
      today,
      exercises: const [
        Exercise(name: 'Dips', sets: 4, reps: 12),
        Exercise(name: 'Pull-ups', sets: 3, reps: 8),
      ],
    );
    await pump(tester, child: const GymTodayBlock());
    expect(find.text('4×12'), findsOneWidget);
    ChipLabel chip(String text) => tester.widget(
      find.byWidgetPredicate((w) => w is ChipLabel && w.text == text),
    );
    expect(chip('+12 reps in total').accent, isTrue);
    expect(chip('−8 reps in total').accent, isFalse);
  });

  Future<List<SearchHit>> hits(WidgetTester tester, String query) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GymTodayBlock)),
    );
    final sub = container.listen(searchProvider(query), (_, _) {});
    addTearDown(sub.close);
    return sub.read();
  }

  testWidgets('search offers logging and opens what it finds', (tester) async {
    saveSession(today, name: 'Upper body');
    await pump(tester, child: const GymTodayBlock());
    final mine = const GymModule().pages.single.id;
    final found = (await hits(
      tester,
      'upper',
    )).singleWhere((h) => h.pageId == mine);
    final log = (await hits(
      tester,
      '',
    )).singleWhere((h) => h.title == 'Log gym session');

    log.onOpen!(tester.element(find.byType(GymTodayBlock)));
    await tester.pumpAndSettle();
    expect(find.text('Save session'), findsOneWidget);
    await tapText(tester, 'Close');

    await pump(
      tester,
      child: VisitScope(
        visit: Visit(found.pageId!, found.args),
        child: const GymPage(),
      ),
    );
    expect(find.text('Delete session'), findsOneWidget);
    expect(find.text('Upper body'), findsWidgets);
  });

  testWidgets('a workout type goes on the first rest day, with Undo', (
    tester,
  ) async {
    saveDay(0, 'Push');
    await pumpGymPage(tester, store, clock);
    await tapText(tester, 'Edit program');
    expect(
      find.text(
        'New types go on the first rest day (Tuesday). Move them in the '
        'training program below.',
      ),
      findsOneWidget,
    );
    final commits = store.history().length;
    await tapText(tester, 'Upper');
    expect(store.history().length, commits + 1);
    expect(day(1)!.name, 'Upper');
    expect(day(1)!.exercises, const [
      Exercise(name: 'Bench press', sets: 4, reps: 8),
      Exercise(name: 'Barbell row', sets: 4, reps: 8),
      Exercise(name: 'Overhead press', sets: 3, reps: 10),
    ]);
    await tapText(tester, 'Undo');
    expect(day(1)!.exercises, isEmpty);
    await tapText(tester, 'Custom');
    expect(day(1)!.name, 'New workout');
    expect(day(1)!.exercises.single.name, 'New exercise');
  });

  testWidgets('says so when no day is free for a type', (tester) async {
    for (var k = 0; k < 7; k++) {
      saveDay(k, 'Push');
    }
    await pump(tester);
    await tapText(tester, 'Edit program');
    expect(
      find.text('Every day already has a workout. Remove one to add another.'),
      findsOneWidget,
    );
    expect(
      tester.widget<Btn>(find.widgetWithText(Btn, 'Arms')).onPressed,
      isNull,
    );
  });

  testWidgets('seven days share one row on desktop', (tester) async {
    saveDay(0, 'Push');
    await pump(
      tester,
      child: const Center(child: SizedBox(width: 900, child: GymPage())),
    );
    expect(
      tester.getTopLeft(find.text('Sunday')).dy,
      tester.getTopLeft(find.text('Monday')).dy,
    );
  });

  testWidgets('sessions of one past day keep the order of logging', (
    tester,
  ) async {
    saveDay(4, 'Legs');
    await pump(tester);
    for (final kg in ['40', '50']) {
      await tapText(tester, 'Log session');
      await tapLabel(tester, 'Previous day');
      await tester.enterText(input('kg'), kg);
      await tapText(tester, 'Save session');
    }
    expect([for (final s in sessions()) s.exercises.single.kg], [50, 40]);
    expect(find.text('+10 kg'), findsOneWidget);
  });

  testWidgets('a weight that was not touched is not rounded', (tester) async {
    final session = saveSession(
      today,
      exercises: const [Exercise(name: 'Curl', sets: 1, reps: 1, kg: 12.125)],
    );
    await pump(tester);
    await tapText(tester, 'Sat 26 Dec 2026 · 12.1 kg');
    await tester.enterText(input('Reps'), '2');
    await tapText(tester, 'Save session');
    expect(
      repos.of(RecordTypes.gymSession).get(session.id)!.exercises.single.kg,
      12.125,
    );
  });

  testWidgets('history messages read well', (tester) async {
    saveDay(0, 'Upper');
    saveDay(1, 'Pull');
    saveDay(5, 'Upper');
    await pump(tester);
    await tapText(tester, 'Log session');
    await tapText(tester, 'Save session');
    expect(lastMessage(), 'Logged a session: Upper');
    await tapText(tester, 'Edit program');
    await tapLabel(tester, 'Move Upper to Tuesday');
    expect(lastMessage(), 'Swapped Monday (Upper) and Tuesday (Pull)');
  });

  Finder undoBar() => find.byKey(const Key('undo'));

  testWidgets('Undo floats over the page', (tester) async {
    saveDay(0, 'Push');
    await pumpGymPage(tester, store, clock, size: phone);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Make rest day');
    expect(
      find.descendant(
        of: undoBar(),
        matching: find.text('Made Monday a rest day.'),
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Undo');
    expect(day(0)!.exercises, [bench]);
  });

  testWidgets('an old Undo does not overwrite a newer workout', (tester) async {
    saveDay(0, 'Push');
    await pumpGymPage(tester, store, clock);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Make rest day');
    saveDay(0, 'Legs');
    await tester.pumpAndSettle();
    await tapText(tester, 'Undo');
    expect(day(0)!.name, 'Legs');
    expect(find.textContaining('Monday was changed since'), findsOneWidget);
  });

  testWidgets('an old Undo does not remove an edited type', (tester) async {
    await pumpGymPage(tester, store, clock);
    await tapText(tester, 'Edit program');
    await tapText(tester, 'Upper');
    saveDay(0, 'Chest');
    await tester.pumpAndSettle();
    await tapText(tester, 'Undo');
    expect(day(0)!.name, 'Chest');
    expect(find.textContaining('Monday was changed since'), findsOneWidget);
  });

  testWidgets('seven days share one row beside the sidebar', (tester) async {
    for (var k = 0; k < 7; k++) {
      saveDay(k, 'Push');
    }
    await pumpAt(
      tester,
      Row(
        children: [
          const SizedBox(width: 220),
          Expanded(child: appPage('gym')),
        ],
      ),
      size: const Size(1001, 800),
      store: store,
      clock: clock,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Sunday')).dy,
      tester.getTopLeft(find.text('Monday')).dy,
    );
    // No day name breaks in the middle.
    expect(
      tester.getSize(find.text('Wednesday')).height,
      tester.getSize(find.text('Monday')).height,
    );
  });

  testWidgets('an unsaved new session is said below Log session', (
    tester,
  ) async {
    saveDay(5, 'Push');
    await pumpGymPage(tester, store, clock, size: phone);
    await tapText(tester, 'Log session');
    await tester.enterText(input('kg'), '70');
    await tapText(tester, 'Close');
    final notice = find.text('You have a session that is not saved.');
    final button = tester.getBottomLeft(
      find.widgetWithText(Btn, 'Log session'),
    );
    expect(tester.getTopLeft(notice).dy, greaterThan(button.dy));
    expect(
      tester.getTopLeft(notice).dy,
      lessThan(tester.getTopLeft(find.text('Compare sessions')).dy),
    );
    await tapText(tester, 'Continue');
    expect(find.text('70'), findsOneWidget);
  });

  testWidgets('the volume text does not name a colour', (tester) async {
    saveSession(today);
    await pump(tester);
    expect(find.textContaining('the latest on the right'), findsOneWidget);
    expect(find.textContaining('dark'), findsNothing);
  });

  group('a failed write is said', () {
    late FailingStore failing;
    setUp(() => failing = FailingStore(store));

    Future<void> open(WidgetTester tester) =>
        pumpGymPage(tester, failing, clock);

    Finder problem(String text) => find.textContaining(text);

    testWidgets('in the day dialog, which keeps the input', (tester) async {
      saveDay(0, 'Push');
      await open(tester);
      await tapText(tester, 'Edit program');
      await tapText(tester, 'Edit');
      await tester.enterText(input('Workout type'), 'Chest');
      failing.failing = true;
      await tapText(tester, 'Save day');
      expect(problem('This could not be saved.'), findsOneWidget);
      expect(problem('Your changes are still here.'), findsOneWidget);
      expect(problem('disk full'), findsOneWidget);
      expect(find.text('Chest'), findsOneWidget);
      failing.failing = false;
      await tapText(tester, 'Save day');
      expect(day(0)!.name, 'Chest');
    });

    testWidgets('in the session dialog, for saving and deleting', (
      tester,
    ) async {
      saveSession(today);
      await open(tester);
      await tapText(tester, 'Sat 26 Dec 2026 · 1,920 kg');
      await tester.enterText(input('kg'), '70');
      failing.failing = true;
      await tapText(tester, 'Save session');
      expect(problem('This could not be saved.'), findsOneWidget);
      expect(problem('disk full'), findsOneWidget);
      expect(find.text('70'), findsOneWidget);
      await tapText(tester, 'Delete session');
      expect(problem('This could not be deleted.'), findsOneWidget);
      expect(problem('disk full'), findsOneWidget);
      expect(find.text('Save session'), findsOneWidget);
      expect(undoBar(), findsNothing);
      expect(sessions().single.exercises.single.kg, 60);
    });

    testWidgets('by the day card for a rest day and a move', (tester) async {
      saveDay(0, 'Push');
      await open(tester);
      await tapText(tester, 'Edit program');
      failing.failing = true;
      await tapText(tester, 'Make rest day');
      expect(problem('disk full'), findsOneWidget);
      expect(undoBar(), findsNothing);
      expect(day(0)!.name, 'Push');
      failing.failing = false;
      await tapLabel(tester, 'Move Push to Tuesday');
      expect(problem('disk full'), findsNothing);
      failing.failing = true;
      await tapLabel(tester, 'Move Push to Wednesday');
      expect(problem('disk full'), findsOneWidget);
      expect(day(1)!.name, 'Push');
    });

    testWidgets('below the workout types', (tester) async {
      await open(tester);
      await tapText(tester, 'Edit program');
      failing.failing = true;
      await tapText(tester, 'Upper');
      expect(problem('This could not be saved.'), findsOneWidget);
      expect(problem('disk full'), findsOneWidget);
      expect(undoBar(), findsNothing);
      expect(
        tester.getTopLeft(problem('disk full')).dy,
        lessThan(tester.getTopLeft(find.text('Monday')).dy),
      );
    });
  });

  Future<void> pumpBesideSidebar(
    WidgetTester tester,
    double width, [
    Store? used,
  ]) async {
    await pumpAt(
      tester,
      Row(
        children: [
          const SizedBox(width: 220),
          Expanded(child: appPage('gym')),
        ],
      ),
      size: Size(width, 900),
      store: used ?? store,
      clock: clock,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a draft in a narrow card is said below the week', (
    tester,
  ) async {
    for (var k = 0; k < 7; k++) {
      saveDay(k, 'Push');
    }
    await pumpBesideSidebar(tester, 1001);
    await tapText(tester, 'Edit program');
    final before = tester.getTopLeft(find.text('Edit').last).dy;
    await tap(tester, find.text('Edit').first);
    await tester.enterText(input('Workout type'), 'Chest');
    await tapText(tester, 'Close');
    expect(find.text('Monday: not saved.'), findsOneWidget);
    // One line, so no word is broken.
    expect(
      tester.getSize(find.text('Continue')).height,
      tester.getSize(find.text('Edit').first).height,
    );
    expect(
      tester.getTopLeft(find.text('Monday: not saved.')).dy,
      greaterThan(tester.getBottomLeft(find.text('Make rest day').first).dy),
    );
    expect(tester.getTopLeft(find.text('Edit').last).dy, before);
    await tapText(tester, 'Continue');
    expect(find.text('Chest'), findsOneWidget);
  });

  testWidgets('exercise lines wrap rather than cut off sets and reps', (
    tester,
  ) async {
    saveDay(0, 'Push', const [
      Exercise(name: 'Overhead press', sets: 4, reps: 8, kg: 62.5),
    ]);
    for (final width in [1001.0, 1366.0]) {
      await pumpBesideSidebar(tester, width);
      final line = find.text('Overhead press · 4×8 · 62.5 kg');
      expect(
        tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
        isFalse,
      );
      expect(tester.widget<Text>(line).maxLines, isNull);
    }
  });

  testWidgets('a failed move in a narrow card is said below the week', (
    tester,
  ) async {
    saveDay(0, 'Push');
    final failing = FailingStore(store);
    await pumpBesideSidebar(tester, 1001, failing);
    await tapText(tester, 'Edit program');
    failing.failing = true;
    await tapText(tester, 'Make rest day');
    final problem = find.textContaining('Monday: This could not be saved.');
    expect(problem, findsOneWidget);
    expect(
      tester.getTopLeft(problem).dy,
      greaterThan(tester.getBottomLeft(find.text('Make rest day')).dy),
    );
  });

  for (final width in [1001.0, 1600.0]) {
    testWidgets('a card error goes when the day is saved, at $width', (
      tester,
    ) async {
      saveDay(0, 'Push');
      final failing = FailingStore(store);
      await pumpBesideSidebar(tester, width, failing);
      await tapText(tester, 'Edit program');
      failing.failing = true;
      await tapText(tester, 'Make rest day');
      expect(find.textContaining('disk full'), findsOneWidget);
      saveDay(0, 'Legs');
      await tester.pumpAndSettle();
      expect(find.textContaining('disk full'), findsNothing);
    });

    testWidgets('a card error goes with edit mode, at $width', (tester) async {
      saveDay(0, 'Push');
      final failing = FailingStore(store);
      await pumpBesideSidebar(tester, width, failing);
      await tapText(tester, 'Edit program');
      failing.failing = true;
      await tapText(tester, 'Make rest day');
      await tapText(tester, 'Done');
      expect(find.textContaining('disk full'), findsNothing);
      await tapText(tester, 'Edit program');
      expect(find.textContaining('disk full'), findsNothing);
    });
  }
}
