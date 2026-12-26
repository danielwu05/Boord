import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/calendar/agenda_block.dart';
import 'package:borrd/features/calendar/calendar_module.dart';
import 'package:borrd/features/calendar/calendar_page.dart';
import 'package:borrd/features/calendar/plan_chips.dart';
import 'package:borrd/features/calendar/week_view.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'helpers.dart';

const _long =
    'Lecture: introduction to quantum mechanics in room 204, building C, '
    'with Professor Wolfeschlegelsteinhausen';

void main() {
  Future<void> show(
    WidgetTester tester, {
    Size size = desktop,
    Object? args,
  }) async {
    await pumpAt(tester, inShell(const CalendarPage(), args: args), size: size);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  Finder column(Day day) => find.byKey(ValueKey(day));

  void setWeekStart(TestData data, WeekStart start) =>
      data.save(const Settings().copyWith(weekStart: start));

  testWidgets('adds an event as one commit', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Dentist');
    await tester.enterText(input('Start time'), '15:00');
    await tester.pump();
    // The end moved along.
    expect(find.text('16:00'), findsOneWidget);
    await press(tester, find.text('Study').last);
    await press(tester, find.text('Add event'));
    final event = data.events.single;
    expect(event.title, 'Dentist');
    expect(event.start, testDay.at(15).toUtc());
    expect(event.end, testDay.at(16).toUtc());
    expect(event.category, Category.study);
    expect(data.messages, ['Added the event "Dentist"']);
    expect(find.text('15:00 Dentist'), findsOneWidget);
  });

  testWidgets('says why an event cannot be saved', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, find.text('Event'));
    await press(tester, find.text('Add event'));
    expect(find.text('Give the event a title.'), findsOneWidget);
    await tester.enterText(input('Title'), 'x');
    await tester.enterText(input('End time'), '3:00');
    await tester.pump();
    expect(find.text('The event ends before it starts.'), findsOneWidget);
    await tester.enterText(input('End time'), 'soon');
    await tester.pump();
    expect(find.text('Type times like 14:30.'), findsOneWidget);
    expect(data.events, isEmpty);
  });

  testWidgets('edits only what changed and keeps other changes', (
    tester,
  ) async {
    final data = TestData();
    final event = data.event('Old', testDay.at(12), testDay.at(13));
    await show(tester);
    await press(tester, find.text('12:00 Old'));
    data.save(event.copyWith(notes: 'from the phone'));
    await tester.enterText(input('Title'), 'New');
    await press(tester, find.text('Save'));
    expect(data.events.single.title, 'New');
    expect(data.events.single.notes, 'from the phone');
    expect(find.text('12:00 New'), findsOneWidget);
  });

  testWidgets('closing the editor never loses text silently', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, find.text('Event'));
    await press(tester, find.text('Close'));
    expect(find.text('Keep your changes?'), findsNothing);

    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Typed');
    await press(tester, find.text('Close'));
    await press(tester, find.text('Keep editing'));
    expect(find.text('Typed'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await press(tester, find.text('Save'));
    expect(data.events.single.title, 'Typed');

    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Other');
    await press(tester, find.text('Close'));
    await press(tester, find.text('Discard'));
    expect(data.events, hasLength(1));
  });

  testWidgets('deletes with undo', (tester) async {
    final data = TestData();
    final event = data.event(
      'Dentist',
      testDay.at(12),
      testDay.at(13),
      notes: 'n',
    );
    await show(tester);
    await press(tester, find.text('12:00 Dentist'));
    await press(tester, find.text('Delete'));
    expect(data.events, isEmpty);
    await press(tester, find.text('Undo'));
    expect(data.events.single, event);
    expect(find.text('12:00 Dentist'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('filters, with Show all dimmed until something is filtered', (
    tester,
  ) async {
    final data = TestData();
    data.event('Gym', testDay.at(8), testDay.at(9));
    data.block('Algebra', testDay.weekday, 11);
    data.cards('Physics', 4);
    await show(tester);
    Btn all() => tester.widget(find.widgetWithText(Btn, 'Show all'));
    expect(all().onPressed, isNull);
    expect(find.text('08:00 Gym'), findsOneWidget);
    expect(find.text('10:00 Reviews · 4'), findsOneWidget);
    await press(tester, find.text('Personal'));
    await press(tester, find.widgetWithText(TagPill, 'Reviews'));
    expect(find.text('08:00 Gym'), findsNothing);
    expect(find.text('10:00 Reviews · 4'), findsNothing);
    expect(find.text('11:00 Algebra'), findsOneWidget);
    await press(tester, find.text('Show all'));
    expect(all().onPressed, isNull);
    expect(find.text('08:00 Gym'), findsOneWidget);
  });

  testWidgets('placed reviews open to their topics', (tester) async {
    final data = TestData();
    data.cards('Algebra', 2);
    data.cards('Physics', 5);
    await show(tester);
    expect(find.text('Physics'), findsNothing);
    await press(tester, find.text('10:00 Reviews · 7'));
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Algebra'), findsOneWidget);
    await press(tester, find.text('Start'));
    expect(visitOf(tester).page, 'review');
    expect(data.messages, isNot(contains(startsWith('Added'))));
  });

  testWidgets('events at the same time are all visible and open', (
    tester,
  ) async {
    final data = TestData();
    for (var i = 1; i <= 6; i++) {
      data.event('Same $i', testDay.at(12), testDay.at(13));
    }
    for (final (view, size) in [
      ('Week', desktop),
      ('Week', tablet),
      ('Week', phone),
      ('Day', desktop),
      ('Day', phone),
    ]) {
      await show(tester, size: size);
      await press(tester, find.text(view));
      final events = [
        for (var i = 1; i <= 6; i++) find.textContaining('Same $i'),
      ];
      final areas = [for (final event in events) tester.getRect(event)];
      for (final (i, area) in areas.indexed) {
        expect(areas.take(i).any((a) => a.overlaps(area)), isFalse);
      }
      for (final event in events) {
        await press(tester, event);
        expect(find.text('Edit event'), findsOneWidget, reason: '$view $size');
        await press(tester, find.text('Close'));
      }
    }
  });

  testWidgets('the week starts as set', (tester) async {
    final data = TestData();
    for (final (start, first) in [
      (WeekStart.monday, Day(2026, 12, 21)),
      (WeekStart.sunday, Day(2026, 12, 20)),
      (WeekStart.saturday, Day(2026, 12, 26)),
    ]) {
      setWeekStart(data, start);
      await show(tester);
      expect(tester.widget<WeekView>(find.byType(WeekView)).first, first);
      await press(tester, find.text('Month'));
      final names = {
        for (final name in ['Mon', 'Sun', 'Sat'])
          name: tester.getTopLeft(find.text(name)).dx,
      };
      final leftmost = names.entries.reduce(
        (a, b) => a.value < b.value ? a : b,
      );
      expect(leftmost.key.toLowerCase(), start.name.substring(0, 3));
      expect(find.text('December 2026'), findsOneWidget);
    }
  });

  testWidgets('an event across midnight is on both days, one until it is not', (
    tester,
  ) async {
    final data = TestData();
    final next = testDay.addDays(1);
    data.event('Party', testDay.at(22), next.at(2));
    data.event('Film', testDay.at(20), next.at(0));
    data.event('New day', next.at(0), next.at(1));
    data.event('Fair', testDay.addDays(-1).at(9), next.at(9));
    await show(tester);
    Finder on(Day day, String text) =>
        find.descendant(of: column(day), matching: find.text(text));
    expect(on(testDay, 'From 22:00 Party'), findsOneWidget);
    expect(on(next, 'Until 02:00 Party'), findsOneWidget);
    expect(on(testDay, '20:00 Film'), findsOneWidget);
    expect(find.textContaining('Film'), findsOneWidget);
    expect(on(next, '00:00 New day'), findsOneWidget);
    expect(find.textContaining('New day'), findsOneWidget);
    expect(on(testDay, 'All day Fair'), findsOneWidget);

    await press(tester, find.text('Day'));
    expect(find.text('All day Fair'), findsOneWidget);
    expect(find.text('20:00–00:00 Film'), findsOneWidget);
    await press(tester, find.bySemanticsLabel('Next day'));
    expect(find.text('00:00–01:00 New day'), findsOneWidget);
    expect(find.text('Until 02:00 Party'), findsOneWidget);
  });

  testWidgets('an empty hour adds an event at that time', (tester) async {
    final data = TestData();
    await show(tester, args: Day(2027, 1, 5));
    expect(find.text('Tuesday 5 January 2027'), findsOneWidget);
    await press(tester, find.bySemanticsLabel('Add an event at 14:00'));
    await tester.enterText(input('Title'), 'Call');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(data.events.single.start, Day(2027, 1, 5).at(14).toUtc());
    expect(find.text('14:00–15:00 Call'), findsOneWidget);
  });

  testWidgets('goes back and forth, and to today', (tester) async {
    TestData();
    await show(tester);
    expect(find.text('Mon 21 Dec – Sun 27 Dec'), findsOneWidget);
    expect(find.text('Back to today'), findsNothing);
    await press(tester, find.bySemanticsLabel('Next week'));
    expect(find.text('Mon 28 Dec – Sun 3 Jan 2027'), findsOneWidget);
    await press(tester, find.text('Month'));
    await press(tester, find.bySemanticsLabel('Next month'));
    expect(find.text('February 2027'), findsOneWidget);
    await press(tester, find.text('Back to today'));
    expect(find.text('December 2026'), findsOneWidget);
    await press(tester, find.bySemanticsLabel(RegExp('^Friday 25 December')));
    expect(find.text('Friday 25 December'), findsOneWidget);
  });

  testWidgets('opens the event it is given, also a deleted one', (
    tester,
  ) async {
    final data = TestData();
    final event = data.event(
      'Exam',
      Day(2027, 1, 9).at(9),
      Day(2027, 1, 9).at(11),
    );
    await show(tester, args: event);
    expect(find.text('Edit event'), findsOneWidget);
    await press(tester, find.text('Close'));
    expect(find.text('09:00–11:00 Exam'), findsOneWidget);
    data.repos.of(RecordTypes.calEvent).delete(event.id, message: 'm');
    await show(tester, args: event);
    expect(find.text('Edit event'), findsNothing);
    expect(find.text('Saturday 9 January 2027'), findsOneWidget);
  });

  testWidgets('days with a clock change open in every view', (tester) async {
    final data = TestData();
    for (var i = 0; i < 366; i++) {
      final day = Day(2026, 1, 1).addDays(i);
      if (day.addDays(1).at(0).difference(day.at(0)).inHours == 24) continue;
      for (var hour = 0; hour < 24; hour++) {
        data.event('At $hour', day.at(hour), day.at(hour + 1));
      }
      await show(tester, args: day);
      for (var hour = 0; hour < 24; hour++) {
        expect(find.textContaining(RegExp('At $hour\$')), findsOneWidget);
      }
      await press(tester, find.text('Week'));
      expect(find.textContaining(RegExp(r'At \d')), findsWidgets);
    }
  });

  testWidgets('the Today block lists the day in order', (tester) async {
    final data = TestData(testDay.at(14));
    for (var hour = 8; hour < 20; hour += 2) {
      data.event('At $hour', testDay.at(hour), testDay.at(hour + 1));
    }
    data.cards('Physics', 7);
    await pumpAt(tester, inShell(const AgendaBlock()));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Today · Sat 26 Dec'), findsOneWidget);
    expect(find.text('Review session · 7 items'), findsOneWidget);
    expect(find.text('At 8'), findsNothing);
    expect(find.text('At 18'), findsOneWidget);
    expect(find.text('+ 2 more'), findsOneWidget);
    expect(find.textContaining('first free slot'), findsOneWidget);
    await press(tester, find.text('At 18'));
    expect(visitOf(tester).page, 'calendar');
    expect((visitOf(tester).args! as CalEvent).title, 'At 18');
  });

  testWidgets('the Today block says when the day is empty', (tester) async {
    TestData();
    await pumpAt(tester, inShell(const AgendaBlock()));
    expect(find.text('No events today.'), findsOneWidget);
  });

  testWidgets('search finds events, coming ones first', (tester) async {
    final data = TestData();
    data.event(
      'Exam old',
      testDay.addDays(-9).at(9),
      testDay.addDays(-9).at(9),
    );
    data.event('Exam new', testDay.addDays(9).at(9), testDay.addDays(9).at(9));
    await pumpAt(tester, inShell(const AgendaBlock()));
    final container = containerOf(tester);
    final hits = container
        .read(searchProvider('exam'))
        .where((h) => h.kind == 'Events');
    expect(hits.map((h) => h.title), ['Exam new', 'Exam old']);
    expect(hits.first.sub, '04/01/2027 · 09:00');
    container.read(searchProvider('new ev')).single.onOpen!(
      tester.element(find.byType(AgendaBlock)),
    );
    await tester.pumpAndSettle();
    expect(find.text('New event'), findsOneWidget);
    expect(const CalendarModule().todayBlocks.single.key, 'agenda');
  });

  group('fits everywhere', () {
    void fill(TestData data) {
      for (var i = 0; i < 4; i++) {
        data.event(_long, testDay.at(9 + i), testDay.addDays(i % 3).at(12 + i));
        data.block('$_long $i', i, 9 + i, category: Category.values[i]);
      }
      for (var i = 0; i < 6; i++) {
        data.cards('$_long $i', 3);
      }
      data.save(const Settings().copyWith(time24: false));
    }

    for (final view in CalendarView.values) {
      for (final full in [false, true]) {
        testWidgets('${view.name}, ${full ? 'long' : 'empty'}', (tester) async {
          final data = TestData(testDay.at(21, 55));
          if (full) fill(data);
          await expectNoOverflowEverywhere(
            tester,
            (_) => inShell(_Showing(view, open: full)),
          );
          if (full && view != CalendarView.month) {
            expect(find.text('+ 2 more topics'), findsOneWidget);
          }
        });
      }
    }

    testWidgets('Today block', (tester) async {
      fill(TestData());
      await expectNoOverflowEverywhere(
        tester,
        (_) => inShell(const AgendaBlock()),
      );
    });

    testWidgets('editor', (tester) async {
      final data = TestData();
      final event = data.event(
        _long,
        testDay.at(9),
        testDay.at(10),
        notes: _long,
      );
      await expectNoOverflowEverywhere(
        tester,
        (_) => inShell(const CalendarPage(), args: event),
      );
      expect(find.text('Edit event'), findsOneWidget);
    });
  });

  for (final (name, size) in [
    ('phone', const Size(390, 1500)),
    ('tablet', const Size(820, 1180)),
    ('desktop', const Size(1366, 900)),
  ]) {
    for (final view in CalendarView.values) {
      for (final brightness in Brightness.values) {
        testWidgets('shot $name ${view.name} ${brightness.name}', (
          tester,
        ) async {
          final data = TestData();
          for (final day in [0, 2, 4]) {
            data.block('Thermodynamics lecture', day, 9, length: 2);
            data.block('Study', day, 16, length: 2, category: Category.study);
          }
          data.block('Reviews', 5, 19, category: Category.review);
          data.event('Dentist', testDay.at(11), testDay.at(12));
          data.event('Reading club', testDay.at(11), testDay.at(13));
          data.event('Trip to Lyon', testDay.at(20), Day(2026, 12, 28).at(11));
          data.cards('Entropy', 12);
          data.cards('French verbs', 8);
          await pumpAt(
            tester,
            inShell(_Showing(view, open: true)),
            size: size,
            brightness: brightness,
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          if (view != CalendarView.month) {
            expect(find.text('Entropy'), findsOneWidget);
          }
          await shot(tester, 'calendar-$name-${view.name}-${brightness.name}');
        });
      }
    }
  }
}

/// The calendar in a certain view, with the reviews [open].
class _Showing extends ConsumerStatefulWidget {
  const _Showing(this.view, {required this.open});

  final CalendarView view;
  final bool open;

  @override
  ConsumerState<_Showing> createState() => _ShowingState();
}

class _ShowingState extends ConsumerState<_Showing> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(calendarLookProvider.notifier).show(widget.view);
    });
    if (widget.open) _openReviews(3);
  }

  /// Opens the reviews in the first of the next [frames] that shows them.
  void _openReviews(int frames) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || frames == 0) return;
        if (!_open()) _openReviews(frames - 1);
      });

  bool _open() {
    var opened = false;
    void visit(Element element) {
      if (element.widget case ReviewChip()) {
        void press(Element e) {
          if (e.widget case final Pressable p) {
            p.onTap!();
            opened = true;
          } else {
            e.visitChildren(press);
          }
        }

        press(element);
      } else {
        element.visitChildren(visit);
      }
    }

    context.visitChildElements(visit);
    return opened;
  }

  @override
  Widget build(BuildContext context) => const CalendarPage();
}
