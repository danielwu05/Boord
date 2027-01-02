import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/features/calendar/calendar_page.dart';
import 'package:borrd/features/calendar/day_plan.dart';
import 'package:borrd/shell/day_input.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import 'helpers.dart';

void main() {
  Future<void> show(WidgetTester tester, {Object? args, Size size = desktop}) =>
      pumpAt(tester, appPage('calendar', args: args), size: size);

  CalEvent rent(TestData data) => data.save(
    data
        .event('Rent', testDay.at(0), testDay.addDays(1).at(0))
        .copyWith(repeat: const EventRepeat(RepeatUnit.month)),
  );

  List<String> titles(WidgetTester tester, Day day) => [
    for (final item in containerOf(tester).read(dayPlanProvider(day)).items)
      item.title,
  ];
  final next = Day(testDay.year, testDay.month + 1, testDay.date);

  testWidgets('a bill is added with its rule', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, find.text('Event'));
    await tester.enterText(find.byType(EditableText).first, 'Rent');
    await press(tester, find.text('All day'));
    expect(find.text('Start time'), findsNothing);
    await press(tester, find.text('Does not repeat'));
    await press(tester, find.text('Monthly').last);
    await tester.enterText(input('Every how many months'), '0');
    await press(tester, find.text('Add event'));
    expect(find.textContaining('from 1 to 99'), findsOneWidget);
    await tester.enterText(input('Every how many months'), '3');
    await press(tester, find.text('Add event'));
    final event = data.repos.of(RecordTypes.calEvent).all().single;
    expect(event.isAllDay, isTrue);
    expect(event.repeat, const EventRepeat(RepeatUnit.month, every: 3));
    expect(find.text('All day Rent'), findsOneWidget);
    expect(titles(tester, next), isEmpty);
    expect(titles(tester, Day(testDay.year, testDay.month + 3, testDay.date)), [
      'Rent',
    ]);
  });

  testWidgets('one date changes, the others stay', (tester) async {
    final data = TestData();
    rent(data);
    await show(tester, args: next);
    await press(tester, find.text('All day Rent'));
    expect(find.textContaining('repeats every month'), findsOneWidget);
    await press(tester, find.textContaining('Only '));
    expect(find.text('Edit this date'), findsOneWidget);
    expect(find.text('Repeats'), findsNothing);
    await tester.enterText(find.byType(EditableText).first, 'Rent, higher');
    await press(tester, find.text('Save'));
    expect(titles(tester, next), ['Rent, higher']);
    expect(titles(tester, testDay), ['Rent']);
    expect(titles(tester, Day(next.year, next.month + 1, next.date)), ['Rent']);
  });

  testWidgets('one date is deleted, with undo', (tester) async {
    final data = TestData();
    rent(data);
    await show(tester, args: next);
    await press(tester, find.text('All day Rent'));
    await press(tester, find.textContaining('Only '));
    await press(tester, find.text('Delete'));
    expect(titles(tester, next), isEmpty);
    expect(titles(tester, testDay), ['Rent']);
    await press(tester, find.text('Undo'));
    expect(titles(tester, next), ['Rent']);
  });

  testWidgets('all dates change together, and can stop repeating', (
    tester,
  ) async {
    final data = TestData();
    final event = rent(data);
    await show(tester, args: next);
    await press(tester, find.text('All day Rent'));
    await press(tester, find.text('All dates'));
    expect(tester.widget<DayInput>(find.byType(DayInput).first).value, testDay);
    await press(tester, find.text('Monthly'));
    await press(tester, find.text('Does not repeat').last);
    await press(tester, find.text('Save'));
    expect(data.repos.of(RecordTypes.calEvent).get(event.id)!.repeat, isNull);
    expect(titles(tester, next), isEmpty);
  });

  testWidgets('leaving the question changes nothing', (tester) async {
    final data = TestData();
    final event = rent(data);
    await show(tester, args: event);
    await press(tester, find.text('Close'));
    expect(data.repos.of(RecordTypes.calEvent).all(), [event]);
  });

  testWidgets('dates that overlap are all shown', (tester) async {
    final data = TestData();
    data.save(
      data
          .event('Trip', testDay.at(9), testDay.addDays(2).at(10))
          .copyWith(repeat: const EventRepeat(RepeatUnit.day)),
    );
    await show(tester, args: testDay.addDays(5));
    expect(find.byType(EventChip), findsNWidgets(3));
    for (final view in ['Week', 'Month']) {
      await press(tester, find.text(view));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the forms fit everywhere', (tester) async {
    final data = TestData();
    final event = rent(data);
    await expectNoOverflowEverywhere(
      tester,
      (_) => inShell(const CalendarPage(), args: event),
      after: () async {
        await tester.pumpAndSettle();
        await press(tester, find.text('All dates'));
      },
    );
  });
}
