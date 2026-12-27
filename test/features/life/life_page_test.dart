import 'package:borrd/core/day.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/life/life_grid.dart';
import 'package:borrd/features/life/life_page.dart';
import 'package:borrd/features/life/life_weeks.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../diary/helpers.dart' show FailingStore;
import '../gym/support.dart';

void main() {
  late Store store;
  late Repos repos;
  final clock = testClock();
  // A Tuesday.
  final birth = Day(2000, 3, 14);

  setUp(() {
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
  });
  tearDown(() {
    repos.dispose();
    store.close();
  });

  Settings settings() =>
      repos.of(RecordTypes.settings).get(Settings.recordId) ?? const Settings();
  void seed({Day? born, int years = 90}) => repos
      .of(RecordTypes.settings)
      .save(
        const Settings().copyWith(birthDate: born ?? birth, lifeYears: years),
        message: 'seed',
      );

  Future<void> pump(WidgetTester tester, {Size size = desktop}) =>
      pumpGym(tester, store, clock, const LifePage(), size: size);

  Finder input(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Field && w.label == label),
    matching: find.byType(TextField),
  );

  Future<void> enter(WidgetTester tester, String d, String m, String y) async {
    await tester.enterText(input('Day'), d);
    await tester.enterText(input('Month'), m);
    await tester.enterText(input('Year'), y);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks for the birth date and saves it', (tester) async {
    await pump(tester);
    expect(find.text('Set your birth date to see your weeks.'), findsOneWidget);
    await enter(tester, '14', '3', '2000');
    expect(settings().birthDate, birth);
    expect(find.byType(LifeGrid), findsOneWidget);
    expect(
      find.text('Every week starts on a Tuesday, the day you were born'),
      findsOneWidget,
    );
  });

  testWidgets('refuses a future or impossible date with a reason', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, '27', '12', '2026');
    expect(
      find.text('Your birth date cannot be in the future.'),
      findsOneWidget,
    );
    await enter(tester, '31', '2', '2000');
    expect(find.text('There is no such date.'), findsOneWidget);
    expect(settings().birthDate, isNull);
  });

  testWidgets('arrow keys and buttons move the selected week', (tester) async {
    seed();
    await pump(tester);
    // 26 December 2026 is in week 1,398, which began on 22 December.
    expect(find.textContaining('Week 1,398 · Tue 22 Dec 2026'), findsOneWidget);
    await tester.tap(find.byType(LifeGrid), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(LifeGrid));
    Focus.of(
      tester.element(
        find
            .descendant(
              of: find.byType(LifeGrid),
              matching: find.byType(CustomPaint),
            )
            .first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Week 1 · Tue 14 Mar 2000'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.textContaining('Week 2 · Tue 21 Mar 2000'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.textContaining('age 1'), findsOneWidget);
    final back = find.byWidgetPredicate(
      (w) => w is IconBtn && w.label == 'Previous year',
    );
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.textContaining('Week 2 · '), findsOneWidget);
  });

  testWidgets('a new birth date goes back to the current week', (tester) async {
    seed();
    await pump(tester);
    final back = find.byWidgetPredicate(
      (w) => w is IconBtn && w.label == 'Previous year',
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(back);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.enterText(input('Year'), '2001');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(settings().birthDate, Day(2001, 3, 14));
    expect(find.textContaining('age 25 · this week'), findsOneWidget);
  });

  testWidgets('a tap picks the week under it', (tester) async {
    seed();
    for (final size in [phone, desktop]) {
      await pump(tester, size: size);
      final grid = find.byType(LifeGrid);
      await tester.ensureVisible(grid);
      await tester.pumpAndSettle();
      final geometry = tester.state<LifeGridState>(grid).geometry;
      final origin = tester.getTopLeft(
        find.descendant(of: grid, matching: find.byType(CustomPaint)).first,
      );
      await tester.tapAt(origin + geometry.rect(0, 30).center);
      await tester.pumpAndSettle();
      expect(find.textContaining('Week 31 · '), findsOneWidget);
      // Every year has 52 cells in aligned columns.
      final perLine = size == phone ? 26 : 52;
      for (var i = 0; i < 52; i++) {
        expect(geometry.rect(1, i).left, geometry.rect(0, i % perLine).left);
      }
      expect(geometry.rect(0, 51).right, lessThanOrEqualTo(geometry.width));
    }
  });

  testWidgets('describes the selection to screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    seed();
    await pump(tester);
    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^Life in weeks, ')),
    );
    expect(node.value, contains('Week 1,398'));
    handle.dispose();
  });

  testWidgets('the grid is its own layer and repaints for new text sizes', (
    tester,
  ) async {
    final life = LifeWeeks.compute(
      birth: birth,
      today: Day(2026, 12, 26),
      years: 90,
    );
    final scale = ValueNotifier(1.0);
    addTearDown(scale.dispose);
    await pumpAt(
      tester,
      scrolled(
        ValueListenableBuilder(
          valueListenable: scale,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(value)),
            child: LifeGrid(
              life: life,
              selected: 0,
              onSelected: (_) {},
              describe: (cell) => '$cell',
            ),
          ),
        ),
      ),
      size: desktop,
    );
    final paint = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is GridPainter,
    );
    expect(
      tester
          .widget<RepaintBoundary>(
            find
                .ancestor(of: paint, matching: find.byType(RepaintBoundary))
                .first,
          )
          .child,
      isA<CustomPaint>(),
    );
    final before = tester.widget<CustomPaint>(paint).painter!;
    scale.value = 1.6;
    await tester.pumpAndSettle();
    final after = tester.widget<CustomPaint>(paint).painter!;
    expect(after.shouldRepaint(before), isTrue);
  });

  testWidgets('a failed save is said and keeps what was typed', (tester) async {
    final failing = FailingStore(store)..failing = true;
    await pumpGym(tester, failing, clock, const LifePage());
    await enter(tester, '14', '3', '2000');
    expect(find.textContaining('This could not be saved.'), findsOneWidget);
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.text('2000'), findsOneWidget);
    expect(settings().birthDate, isNull);
  });

  group('the grid repaints when only', () {
    Future<GridPainter> painter(WidgetTester tester) async {
      seed();
      await pump(tester, size: desktop);
      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is GridPainter,
      );
      return tester.widget<CustomPaint>(paint).painter! as GridPainter;
    }

    GridPainter having(GridPainter old, GridGeometry geometry) => GridPainter(
      life: old.life,
      geometry: geometry,
      selected: old.selected,
      tokens: old.tokens,
      labelStyle: old.labelStyle,
    );

    testWidgets('the left edge moves', (tester) async {
      final old = await painter(tester);
      expect(having(old, old.geometry.copyWith()).shouldRepaint(old), isFalse);
      final moved = old.geometry.copyWith(left: old.geometry.left + 1);
      expect(having(old, moved).shouldRepaint(old), isTrue);
    });

    testWidgets('the text size changes', (tester) async {
      final old = await painter(tester);
      final larger = old.geometry.copyWith(textScale: 1.01);
      expect(having(old, larger).shouldRepaint(old), isTrue);
    });
  });

  group('fits', () {
    testWidgets('when empty', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => scoped(store, clock, const LifePage()),
      );
    });
    testWidgets('with 120 years', (tester) async {
      seed(born: Day(1900, 1, 1), years: 120);
      await expectNoOverflowEverywhere(
        tester,
        (_) => scoped(store, clock, const LifePage()),
      );
    });
  });
}
