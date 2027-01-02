import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/exam/exam_page.dart';
import 'package:borrd/features/exam/exam_today.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

void main() {
  late Store store;

  Future<void> open(
    WidgetTester tester, {
    bool full = true,
    Object? args,
    Widget? widget,
  }) async {
    final clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    if (full) fillStore(store);
    await pumpAt(
      tester,
      widget ?? appPage('exam', args: args),
      size: const Size(1366, 2400),
      store: store,
      clock: clock,
    );
    await tester.pumpAndSettle();
  }

  List<Exam> exams(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(ExamPage)),
    listen: false,
  ).read(examsProvider);

  testWidgets('a new exam asks for a name and a day', (tester) async {
    await open(tester, full: false);
    expect(find.textContaining('No exams yet'), findsOneWidget);
    await tester.tap(find.text('Exam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exam'));
    await tester.pumpAndSettle();
    expect(find.text('Write which exam it is.'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Statistics');
    await tester.tap(find.text('Add exam'));
    await tester.pumpAndSettle();
    expect(find.text('Choose the day of the exam.'), findsOneWidget);
    await tester.tap(find.text('Choose a day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('31'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exam'));
    await tester.pumpAndSettle();
    final exam = exams(tester).single;
    expect(exam.name, 'Statistics');
    expect(exam.day, Day(2026, 12, 31));
    expect(find.textContaining('in 5 days'), findsWidgets);
    expect(find.textContaining('Choose the topics'), findsOneWidget);
  });

  testWidgets('the next exam opens, and another one on tap', (tester) async {
    await open(tester);
    expect(find.text('Thermodynamics final'), findsNWidgets(2));
    await tester.tap(find.text('Calculus II midterm'));
    await tester.pumpAndSettle();
    expect(find.text('Calculus II midterm'), findsNWidgets(2));
    expect(find.text('Never let recall fall below'), findsNothing);
  });

  testWidgets('exam mode and its target are saved at once', (tester) async {
    await open(tester);
    await tester.tap(find.text('98%'));
    await tester.pumpAndSettle();
    expect(exams(tester).first.target, 98);
    await tester.tap(find.text('Exam mode for this exam'));
    await tester.pumpAndSettle();
    expect(exams(tester).first.isOn, isFalse);
    expect(find.textContaining('with exam mode'), findsOneWidget);
  });

  testWidgets('a deleted exam can come back', (tester) async {
    await open(tester);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Delete'));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(exams(tester), hasLength(1));
    expect(find.text('Calculus II midterm'), findsNWidgets(2));
  });

  testWidgets('Today counts down to the next exam', (tester) async {
    await open(
      tester,
      widget: const SingleChildScrollView(child: ExamCountdown()),
    );
    expect(find.text('12'), findsOneWidget);
    expect(find.text('days until Thermodynamics final'), findsOneWidget);
    expect(find.textContaining('Expected recall'), findsOneWidget);
    expect(find.byType(Block), findsOneWidget);
  });
}
