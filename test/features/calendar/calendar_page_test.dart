import 'package:borrd/shell/new_tag.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/calendar/agenda_block.dart';
import 'package:borrd/features/calendar/calendar_module.dart';
import 'package:borrd/features/calendar/calendar_page.dart';
import 'package:borrd/features/calendar/calendar_size.dart';
import 'package:borrd/features/calendar/plan_chips.dart';
import 'package:borrd/features/calendar/week_view.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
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
    await pumpAt(tester, appPage('calendar', args: args), size: size);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  Finder column(Day day) => find.byKey(ValueKey(day));

  void setWeekStart(TestData data, WeekStart start) =>
      data.save(const Settings().copyWith(weekStart: start));

  testWidgets('own tags: made on the page and in an event, and filter', (
    tester,
  ) async {
    final data = TestData();
    List<Tag> tags() => data.repos.of(RecordTypes.tag).all();
    final typed = find.descendant(
      of: find.byType(NewTag),
      matching: find.byType(EditableText),
    );
    await show(tester);
    await press(tester, find.text('+ Tag'));
    await tester.enterText(typed, 'Exam');
    await tester.pump();
    await press(tester, find.text('Add'));
    expect(tags().map((t) => t.name), ['Exam']);

    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Finals');
    final dialog = find.byType(NewTag).last;
    await press(tester, find.text('Exam').last);
    await press(
      tester,
      find.descendant(of: dialog, matching: find.text('+ Tag')),
    );
    await tester.enterText(typed.last, 'Physics');
    await tester.pump();
    // Saved with the event, though Add was not pressed.
    final before = data.messages.length;
    await press(tester, find.text('Add event'));
    expect(data.messages.length, before + 1);
    expect(tags().map((t) => t.name), ['Exam', 'Physics']);
    expect(data.events.single.tags, [for (final t in tags()) t.id]);
    expect(
      find.bySemanticsLabel(RegExp('Tags: Exam, Physics')),
      findsOneWidget,
    );

    expect(find.textContaining('Finals'), findsOneWidget);
    await press(tester, find.text('Physics'));
    expect(find.textContaining('Finals'), findsNothing);
    await press(tester, find.text('Show all'));
    expect(find.textContaining('Finals'), findsOneWidget);

    // Deleting a tag that hides an event shows it again.
    await press(tester, find.text('Physics'));
    await press(tester, find.text('Edit tags'));
    await press(tester, find.bySemanticsLabel('Delete the tag Physics'));
    expect(find.textContaining('1 event has this tag'), findsOneWidget);
    await press(tester, find.text('Delete'));
    await tester.enterText(
      find.descendant(
        of: find.bySemanticsLabel(RegExp('Name of the tag Exam')).first,
        matching: find.byType(EditableText),
      ),
      'Test',
    );
    await tester.pump();
    await press(tester, find.text('Done'));
    expect(tags().map((t) => t.name), ['Test']);
    expect(find.textContaining('Finals'), findsOneWidget);
  });

  testWidgets('there are no tags until the user makes some', (tester) async {
    final data = TestData();
    data.event('Lecture', testDay.at(12), testDay.at(13));
    await show(tester);
    final pills = tester.widgetList<TagPill>(find.byType(TagPill));
    expect(pills.map((pill) => pill.text), ['+ Tag']);
    expect(find.text('Show all'), findsNothing);
  });

  testWidgets('events and blocks have the colour of their first tag', (
    tester,
  ) async {
    final data = TestData();
    final exam = data.tag('Exam', 0x123456), lab = data.tag('Lab', 0x654321);
    data.event('Finals', testDay.at(12), testDay.at(13), tags: [exam, lab]);
    data.block('Chemistry', testDay.weekday, 15, tags: [lab]);
    data.event('Nap', testDay.at(17), testDay.at(18), tags: ['gone']);
    await show(tester);
    Color event(String text) =>
        tester.widget<EventChip>(find.widgetWithText(EventChip, text)).color;
    expect(event('12:00 Finals'), const Color(0xff123456));
    expect(
      tester.widget<WeeklyChip>(find.byType(WeeklyChip)).color,
      const Color(0xff654321),
    );
    final tokens = BorrdTheme.of(tester.element(find.byType(EventChip).first));
    expect(event('17:00 Nap'), tokens.mute);
  });

  testWidgets('a tag gets any colour while it is made', (tester) async {
    final data = TestData();
    List<Tag> tags() => data.repos.of(RecordTypes.tag).all();
    Future<void> mix(String code) async {
      await press(
        tester,
        find.bySemanticsLabel(RegExp('Colour of the new tag')),
      );
      await tester.enterText(input('Colour code'), code);
      await press(tester, find.text('Use this colour'));
    }

    await show(tester);
    await press(tester, find.text('+ Tag'));
    await mix('#12ab9f');
    await tester.enterText(find.byType(EditableText), 'Exam');
    await tester.pump();
    await press(tester, find.text('Add'));
    expect(tags().single.color, 0x12ab9f);

    // Also when the event is saved without pressing Add.
    await press(tester, find.text('Event'));
    final dialog = find.byType(NewTag).last;
    await press(
      tester,
      find.descendant(of: dialog, matching: find.text('+ Tag')),
    );
    await mix('fedcba');
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(EditableText)),
      'Lab',
    );
    await tester.enterText(find.byType(EditableText).first, 'Finals');
    await tester.pump();
    await press(tester, find.text('Add event'));
    expect(tags().last.color, 0xfedcba);
  });

  testWidgets('tags fit everywhere', (tester) async {
    final data = TestData();
    final ids = [
      for (var i = 0; i < 5; i++)
        data.save(Tag(id: '', name: 'A tag with quite a long name $i')).id,
    ];
    data.save(
      data
          .event('Exam', testDay.at(12), testDay.at(13))
          .copyWith(tags: [...ids, 'gone']),
    );
    for (final size in [phone, tablet, desktop]) {
      await show(tester, size: size);
      for (final view in ['Day', 'Week', 'Month']) {
        await press(tester, find.text(view));
        expect(tester.takeException(), isNull, reason: '$size $view');
      }
      await press(tester, find.text('Week'));
      await press(tester, find.text('Edit tags'));
      expect(tester.takeException(), isNull, reason: '$size');
      await press(tester, find.text('Done'));
    }
  });

  testWidgets('can be made larger and smaller, and stays so', (tester) async {
    TestData();
    Finder button(String label) => find.bySemanticsLabel(label);
    for (final size in [phone, tablet, desktop]) {
      await show(tester, size: size);
      for (final view in ['Day', 'Week', 'Month']) {
        await press(tester, find.text(view));
        double height() => tester.getSize(find.byType(CalendarScale)).height;
        final normal = height();
        for (var i = 0; i < 3; i++) {
          await press(tester, button('Larger calendar'));
          expect(tester.takeException(), isNull);
        }
        expect(find.text('200%'), findsOneWidget);
        expect(height(), greaterThan(normal));
        await show(tester, size: size);
        expect(find.text('200%'), findsOneWidget);
        await press(tester, find.text(view));
        for (var i = 0; i < 4; i++) {
          await press(tester, button('Smaller calendar'));
          expect(tester.takeException(), isNull);
        }
        expect(find.text('75%'), findsOneWidget);
        expect(height(), lessThan(normal));
        await press(tester, button('Larger calendar'));
      }
    }
  });

  testWidgets('adds an event as one commit', (tester) async {
    final data = TestData();
    final health = data.tag('Health');
    await show(tester);
    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Dentist');
    await tester.enterText(input('Start time'), '15:00');
    await tester.pump();
    // The end moved along.
    expect(find.text('16:00'), findsOneWidget);
    await press(tester, find.text('Health').last);
    await press(tester, find.text('Add event'));
    final event = data.events.single;
    expect(event.title, 'Dentist');
    expect(event.start, testDay.at(15).toUtc());
    expect(event.end, testDay.at(16).toUtc());
    expect(event.tags, [health]);
    expect(data.messages.first, 'Added the event "Dentist"');
    expect(data.messages, hasLength(2));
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

  group('when nothing can be written', () {
    testWidgets('a new event stays in its dialog', (tester) async {
      final data = TestData();
      await show(tester);
      await press(tester, find.text('Event'));
      await tester.enterText(input('Title'), 'Dentist');
      data.failing.failing = true;
      await press(tester, find.text('Add event'));
      expect(find.textContaining('This could not be saved.'), findsOneWidget);
      expect(find.text('Dentist'), findsOneWidget);
      data.failing.failing = false;
      await press(tester, find.text('Add event'));
      expect(data.events.single.title, 'Dentist');
      expect(find.text('New event'), findsNothing);
    });

    testWidgets('Save on closing goes back to the editor', (tester) async {
      final data = TestData();
      data.event('Old', testDay.at(12), testDay.at(13));
      await show(tester);
      await press(tester, find.text('12:00 Old'));
      await tester.enterText(input('Title'), 'Typed');
      await press(tester, find.text('Close'));
      data.failing.failing = true;
      await press(tester, find.text('Save'));
      expect(find.text('Edit event'), findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);
      expect(find.textContaining('This could not be saved.'), findsOneWidget);
      data.failing.failing = false;
      await press(tester, find.text('Save'));
      expect(data.events.single.title, 'Typed');
    });

    testWidgets('deleting and its undo say so', (tester) async {
      final data = TestData();
      final event = data.event('Old', testDay.at(12), testDay.at(13));
      await show(tester);
      await press(tester, find.text('12:00 Old'));
      data.failing.failing = true;
      await press(tester, find.text('Delete'));
      expect(find.textContaining('This could not be deleted.'), findsOneWidget);
      expect(data.events, hasLength(1));
      data.failing.failing = false;
      await press(tester, find.text('Delete'));
      data.failing.failing = true;
      await press(tester, find.text('Undo'));
      expect(find.textContaining('This could not be undone.'), findsOneWidget);
      data.failing.failing = false;
      await press(tester, find.text('Undo'));
      expect(data.events, [event]);
    });
  });

  group('notes changed on two devices', () {
    String notes(WidgetTester tester) =>
        tester.widget<EditableText>(input('Notes')).controller.text;

    /// As when another page listens: the provider then keeps its old list until
    /// the app has been told of a change.
    void holdConflicts(WidgetTester tester) =>
        containerOf(tester).listen(conflictsProvider, (_, _) {});

    testWidgets('are both shown and settled in one commit', (tester) async {
      final data = TestData();
      final event = data.event('Exam', testDay.at(12), testDay.at(13));
      data.conflict(event, here: 'Mine', there: 'Theirs');
      await show(tester);
      await press(tester, find.text('12:00 Exam'));
      expect(notes(tester), allOf(contains('Mine'), contains('Theirs')));
      expect(find.textContaining('changed on several devices'), findsOneWidget);
      // Looking does not settle it.
      await press(tester, find.text('Close'));
      expect(data.store.conflicts(), hasLength(1));

      final before = data.messages.length;
      await press(tester, find.text('12:00 Exam'));
      await tester.enterText(input('Title'), 'Oral exam');
      await tester.enterText(input('Notes'), 'Mine');
      await press(tester, find.text('Save'));
      expect(data.events.single.title, 'Oral exam');
      expect(data.events.single.notes, 'Mine');
      expect(data.store.conflicts(), isEmpty);
      expect(data.messages, hasLength(before + 1));
      expect(find.text('Edit event'), findsNothing);

      // The next edit starts from the settled text.
      await press(tester, find.text('12:00 Oral exam'));
      await tester.enterText(input('Notes'), 'Mine too');
      await press(tester, find.text('Save'));
      expect(data.events.single.notes, 'Mine too');
      expect(data.store.conflicts(), isEmpty);
    });

    testWidgets('both texts can be kept as they are shown', (tester) async {
      final data = TestData();
      final event = data.event('Exam', testDay.at(12), testDay.at(13));
      data.conflict(event, here: 'Mine', there: 'Theirs');
      await show(tester);
      await press(tester, find.text('12:00 Exam'));
      final shown = notes(tester);
      await press(tester, find.text('Save'));
      expect(data.events.single.notes, shown);
      expect(data.store.conflicts(), isEmpty);
    });

    for (final (what, field, text) in [
      ('the notes', 'Notes', 'Typed'),
      ('only the title', 'Title', 'Oral exam'),
    ]) {
      testWidgets('while the editor is open, with $what edited', (
        tester,
      ) async {
        final data = TestData();
        final event = data.event('Exam', testDay.at(12), testDay.at(13));
        await show(tester);
        await press(tester, find.text('12:00 Exam'));
        holdConflicts(tester);
        await tester.enterText(input(field), text);
        // Just before saving, so the app has not been told of it yet.
        data.conflict(event, here: 'Mine', there: 'Theirs');
        await press(tester, find.text('Save'));
        expect(find.textContaining('Your changes are saved'), findsOneWidget);
        expect(notes(tester), contains('Theirs'));
        expect(notes(tester), contains(field == 'Notes' ? text : 'Mine'));
        await tester.enterText(input('Notes'), 'Joined');
        await press(tester, find.text('Save'));
        expect(data.events.single.notes, 'Joined');
        expect(data.store.conflicts(), isEmpty);
        expect(find.text('Edit event'), findsNothing);
      });
    }

    testWidgets('are found in the moment they arrive', (tester) async {
      final data = TestData();
      final event = data.event('Exam', testDay.at(12), testDay.at(13));
      await show(tester);
      holdConflicts(tester);
      final chip = tester.widget<EventChip>(
        find.widgetWithText(EventChip, '12:00 Exam'),
      );
      data.conflict(event, here: 'Mine', there: 'Theirs');
      chip.onTap!();
      await tester.pumpAndSettle();
      expect(notes(tester), allOf(contains('Mine'), contains('Theirs')));
    });
  });

  testWidgets('a move elsewhere cannot leave an event without a length', (
    tester,
  ) async {
    final data = TestData();
    final event = data.event('Exam', testDay.at(12), testDay.at(13));
    await show(tester);
    await press(tester, find.text('12:00 Exam'));
    await tester.enterText(input('End time'), '13:30');
    data.save(
      event.copyWith(
        start: testDay.at(18).toUtc(),
        end: testDay.at(19).toUtc(),
      ),
    );
    await press(tester, find.text('Save'));
    expect(data.events.single.start, testDay.at(12).toUtc());
    expect(data.events.single.end, testDay.at(13, 30).toUtc());
  });

  testWidgets('an edited event stays in view while it touches the days shown', (
    tester,
  ) async {
    final data = TestData();
    data.event('Trip', Day(2026, 12, 18).at(9), Day(2026, 12, 22).at(9));
    await show(tester);
    await press(tester, find.text('Until 09:00 Trip'));
    await tester.enterText(input('Title'), 'Journey');
    await press(tester, find.text('Save'));
    expect(find.text('Mon 21 Dec – Sun 27 Dec'), findsOneWidget);
    // It ends just before the week.
    await press(tester, find.text('Until 09:00 Journey'));
    await press(tester, find.bySemanticsLabel(RegExp('^Ends, ')));
    await press(tester, find.bySemanticsLabel('Monday 21 December 2026'));
    await tester.enterText(input('End time'), '00:00');
    await press(tester, find.text('Save'));
    expect(find.text('Mon 14 Dec – Sun 20 Dec'), findsOneWidget);
  });

  testWidgets('a new event with a tag that is off turns it on', (tester) async {
    TestData()
      ..tag('Health')
      ..tag('Study');
    await show(tester);
    await press(tester, find.text('Health'));
    await press(tester, find.text('Study'));
    await press(tester, find.text('Event'));
    await tester.enterText(input('Title'), 'Dentist');
    await press(tester, find.text('Health').last);
    await press(tester, find.text('Add event'));
    expect(find.text('10:00 Dentist').hitTestable(), findsNothing);
    expect(find.text('11:00 Dentist'), findsOneWidget);
    expect(
      tester.widget<TagPill>(find.widgetWithText(TagPill, 'Study')).selected,
      isFalse,
    );
  });

  for (final size in [desktop, phone]) {
    testWidgets('every view says when the filters hide all, $size', (
      tester,
    ) async {
      final data = TestData();
      final sport = data.tag('Sport');
      data.event('Gym', testDay.at(8), testDay.at(9), tags: [sport]);
      await show(tester, size: size);
      for (final view in ['Day', 'Week', 'Month']) {
        await press(tester, find.text(view));
        expect(find.text('Nothing matches the filters'), findsNothing);
        await press(tester, find.widgetWithText(TagPill, 'Sport'));
        expect(find.text('Nothing matches the filters'), findsOneWidget);
        await press(tester, find.widgetWithText(TagPill, 'Sport'));
      }
    });
  }

  testWidgets('the month counts one review as one', (tester) async {
    final data = TestData();
    data.cards('Physics', 1);
    await show(tester);
    await press(tester, find.text('Month'));
    expect(find.bySemanticsLabel(RegExp(r'\b1 review$')), findsOneWidget);
  });

  testWidgets('the details say what the daily limit leaves', (tester) async {
    final data = TestData();
    data.save(const Settings().copyWith(dailyCap: 2));
    final topics = [
      for (var i = 0; i < 5; i++) data.save(Topic(id: '', name: 'Topic $i')),
    ];
    void review(Topic topic, DateTime at) => data.save(
      Review(
        id: '',
        itemId: topic.id,
        kind: ItemKind.topic,
        grade: 3,
        at: at.toUtc(),
        method: ReviewMethod.quiz,
      ),
    );
    for (final topic in topics) {
      review(topic, testDay.addDays(-60).at(9));
    }
    await show(tester);
    await press(tester, find.textContaining('Reviews · 2').first);
    const today = '2 reviews. 3 more wait because of your limit of 2 a day.';
    expect(find.text(today), findsOneWidget);
    await press(tester, find.textContaining('Reviews · 2').last);
    expect(
      find.text('2 reviews. 1 more waits because of your limit of 2 a day.'),
      findsOneWidget,
    );

    // Also once today's limit is reached.
    for (final topic in topics.take(2)) {
      review(topic, testDay.at(9));
    }
    await show(tester);
    await press(tester, find.text('Reviews · 0'));
    expect(
      find.text(
        'No reviews are left today. 3 wait because of your limit of 2 a day.',
      ),
      findsOneWidget,
    );
    expect(find.text('Start'), findsNothing);
  });

  testWidgets('the Today block moves on while it is open', (tester) async {
    final data = TestData(testDay.at(8, 30));
    for (var hour = 8; hour < 15; hour++) {
      data.event('At $hour', testDay.at(hour), testDay.at(hour + 1));
    }
    await pumpAt(tester, inShell(const AgendaBlock()));
    expect(find.text('At 8'), findsOneWidget);
    expect(find.text('At 13'), findsNothing);
    Future<void> pass(Duration time) async {
      data.clock.current = data.clock.current.add(time);
      await tester.pump(time);
      await tester.pump();
    }

    for (var minute = 0; minute < 29; minute++) {
      await pass(const Duration(minutes: 1));
    }
    expect(find.text('At 8'), findsOneWidget);
    await pass(const Duration(minutes: 1, milliseconds: 1));
    expect(find.text('At 8'), findsNothing);
    expect(find.text('At 13'), findsOneWidget);
  });

  testWidgets('undo leaves an event alone that came back meanwhile', (
    tester,
  ) async {
    final data = TestData();
    final event = data.event('Exam', testDay.at(12), testDay.at(13));
    await show(tester);
    await press(tester, find.text('12:00 Exam'));
    await press(tester, find.text('Delete'));
    final back = data.save(event.copyWith(title: 'Oral exam', notes: 'Room 2'));
    await press(tester, find.text('Undo'));
    expect(data.events, [back]);
    expect(
      find.text('This could not be undone. "Exam" was changed since.'),
      findsOneWidget,
    );
  });

  testWidgets('an event given a tag that is off turns it on', (tester) async {
    final data = TestData();
    final study = data.tag('Study');
    data.event('Exam', testDay.at(12), testDay.at(13));
    await show(tester);
    await press(tester, find.text('Study'));
    await press(tester, find.text('12:00 Exam'));
    await press(tester, find.text('Study').last);
    await press(tester, find.text('Save'));
    expect(data.events.single.tags, [study]);
    expect(find.text('12:00 Exam'), findsOneWidget);
  });

  testWidgets('the Today block moves on when an item ends while it is built', (
    tester,
  ) async {
    final data = TestData();
    for (var hour = 8; hour < 15; hour++) {
      data.event('At $hour', testDay.at(hour), testDay.at(hour + 1));
    }
    final end = testDay.at(9);
    final clock = _SteppingClock(testDay.at(8, 30));
    await pumpAt(tester, inShell(const AgendaBlock()), clock: clock);
    clock
      ..current = end.subtract(const Duration(microseconds: 1))
      ..next = end;
    tester.element(find.byType(AgendaBlock)).markNeedsBuild();
    await tester.pump();
    expect(find.text('At 8'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    expect(find.text('At 8'), findsNothing);
    expect(find.text('At 13'), findsOneWidget);
  });

  testWidgets('filters, with Show all dimmed until something is filtered', (
    tester,
  ) async {
    final data = TestData();
    final sport = data.tag('Sport'), maths = data.tag('Maths');
    data.event('Gym', testDay.at(8), testDay.at(9), tags: [sport]);
    data.block('Algebra', testDay.weekday, 11, tags: [maths]);
    data.cards('Physics', 4);
    await show(tester);
    Btn all() => tester.widget(find.widgetWithText(Btn, 'Show all'));
    expect(all().onPressed, isNull);
    expect(find.text('08:00 Gym'), findsOneWidget);
    expect(find.text('10:00 Reviews · 4'), findsOneWidget);
    await press(tester, find.text('Sport'));
    expect(find.text('08:00 Gym'), findsNothing);
    expect(find.text('11:00 Algebra'), findsOneWidget);
    await press(tester, find.text('Maths'));
    expect(find.text('11:00 Algebra'), findsNothing);
    expect(find.text('10:00 Reviews · 4'), findsOneWidget);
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
    void fill(TestData data, {bool reviews = true}) {
      final tags = [
        for (var i = 0; i < 2; i++)
          data.tag('The longest tag that the app will take $i'),
      ];
      for (var i = 0; i < 4; i++) {
        data.event(
          _long,
          testDay.at(9 + i),
          testDay.addDays(i % 3).at(12 + i),
          tags: tags,
        );
        data.block(
          '$_long $i',
          i,
          9 + i,
          tags: tags,
          reviews: BlockReviews.values[i % 3],
        );
      }
      if (!reviews) return;
      for (var i = 0; i < 6; i++) {
        data.cards('$_long $i', 3);
      }
      data.save(const Settings().copyWith(time24: false, dailyCap: 1));
      for (var i = 0; i < 3; i++) {
        data.save(
          Review(
            id: '',
            itemId: data.save(Topic(id: '', name: _long)).id,
            kind: ItemKind.topic,
            grade: 3,
            at: testDay.addDays(-60).at(9).toUtc(),
            method: ReviewMethod.quiz,
          ),
        );
      }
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
            expect(find.textContaining('because of your limit'), findsWidgets);
          }
        });
      }
    }

    for (final view in CalendarView.values) {
      testWidgets('${view.name}, all filtered', (tester) async {
        fill(TestData(), reviews: false);
        await expectNoOverflowEverywhere(
          tester,
          (_) => inShell(_Showing(view, open: false, off: true)),
        );
        expect(find.text('Nothing matches the filters'), findsWidgets);
      });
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
      data.conflict(event, here: '$_long 1', there: '$_long 2');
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
            data.block(
              'Study',
              day,
              16,
              length: 2,
              reviews: BlockReviews.allowed,
            );
          }
          data.block('Reviews', 5, 19, reviews: BlockReviews.window);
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

/// Goes on to [next] once it has been read.
class _SteppingClock extends FakeClock {
  _SteppingClock(super.current);

  DateTime? next;

  @override
  DateTime now() {
    final time = current;
    current = next ?? current;
    return time;
  }
}

/// The calendar in a certain view, with the reviews [open].
class _Showing extends ConsumerStatefulWidget {
  const _Showing(this.view, {required this.open, this.off = false});

  final CalendarView view;
  final bool open;

  /// Whether every tag is filtered out.
  final bool off;

  @override
  ConsumerState<_Showing> createState() => _ShowingState();
}

class _ShowingState extends ConsumerState<_Showing> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final look = ref.read(calendarLookProvider.notifier)..show(widget.view);
      if (widget.off) {
        for (final tag in ref.read(tagsProvider)) {
          look.toggle(tag.id);
        }
      }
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
