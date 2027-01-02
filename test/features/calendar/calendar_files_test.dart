import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/calendar/calendar_page.dart';
import 'package:borrd/features/calendar/feeds.dart';
import 'package:borrd/platform/files.dart';
import 'package:borrd/platform/web.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../review/support.dart';

String _stamp(Day day, String time) => '${day.key.replaceAll('-', '')}T$time';

void main() {
  late FakeClock clock;
  late Store store;
  late FakeFiles files;
  late FakeWeb web;
  final today = Day.of(testTime);

  String calendar({String title = 'Lecture'}) =>
      'BEGIN:VCALENDAR\n'
      'BEGIN:VEVENT\nUID:1\nSUMMARY:$title\nCATEGORIES:Uni\n'
      'DTSTART:${_stamp(today, '100000')}\nDTEND:${_stamp(today, '113000')}\n'
      'END:VEVENT\n'
      'BEGIN:VEVENT\nUID:2\nSUMMARY:Holiday\n'
      'DTSTART;VALUE=DATE:${today.key.replaceAll('-', '')}\nEND:VEVENT\n'
      'END:VCALENDAR\n';

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    files = FakeFiles();
    web = FakeWeb();
  });

  Future<ProviderContainer> open(WidgetTester tester) async {
    await pumpAt(
      tester,
      appPage('calendar'),
      size: desktop,
      store: store,
      clock: clock,
      overrides: [
        filesProvider.overrideWithValue(files),
        webProvider.overrideWithValue(web),
      ],
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(CalendarPage)),
      listen: false,
    );
  }

  Future<void> press(WidgetTester tester, String text) async {
    await tester.choose(text);
    await tester.pumpAndSettle();
  }

  testWidgets('a file can be imported, and that undone', (tester) async {
    files.nextPick = PickedFile('uni.ics', utf8.encode(calendar()));
    final container = await open(tester);
    await press(tester, 'Files');
    await press(tester, 'Choose a file');
    await press(tester, 'Import 2 events');
    expect(find.textContaining('2 events added'), findsOneWidget);
    final events = container.read(calEventsProvider);
    expect(events, hasLength(2));
    expect(container.read(tagsProvider).single.name, 'Uni');
    expect(find.text('All day Holiday'), findsOneWidget);

    await press(tester, 'Files');
    await press(tester, 'Choose a file');
    await press(tester, 'Import 2 events');
    expect(find.textContaining('in your calendar already.'), findsOneWidget);
    await press(tester, 'Close');
  });

  testWidgets('undoing an import also takes back its tags', (tester) async {
    files.nextPick = PickedFile('uni.ics', utf8.encode(calendar()));
    final container = await open(tester);
    await press(tester, 'Files');
    await press(tester, 'Choose a file');
    await press(tester, 'Import 2 events');
    await press(tester, 'Undo');
    expect(container.read(calEventsProvider), isEmpty);
    expect(container.read(tagsProvider), isEmpty);
  });

  testWidgets('a subscription shows events that cannot be changed', (
    tester,
  ) async {
    web.onSend = (_, _, _, _) => WebAnswer(200, utf8.encode(calendar()));
    final container = await open(tester);
    await press(tester, 'Files');
    await press(tester, 'Subscribe');
    await tester.enterText(
      find.byType(EditableText).first,
      'webcal://uni.example/plan.ics',
    );
    await tester.pumpAndSettle();
    await press(tester, 'Add calendar');
    expect(web.asked, ['GET https://uni.example/plan.ics']);
    expect(find.text('uni.example'), findsOneWidget);
    expect(find.textContaining('2 events, updated'), findsOneWidget);
    await press(tester, 'Close');
    expect(container.read(calEventsProvider), isEmpty);
    expect(container.read(allEventsProvider), hasLength(2));
    await press(tester, 'All day Holiday');
    expect(find.textContaining('can only be changed'), findsOneWidget);
    await press(tester, 'Close');
  });

  ProviderContainer plain() => ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(store),
      clockProvider.overrideWithValue(clock),
      webProvider.overrideWithValue(web),
    ],
  );

  test('subscriptions are kept for when there is no internet', () async {
    web.onSend = (_, _, _, _) => WebAnswer(200, utf8.encode(calendar()));
    var container = plain();
    container
        .read(calFeedRepoProvider)
        .save(
          const CalFeed(id: 'f', name: 'Uni', url: 'https://a.b/c.ics'),
          message: 'm',
        );
    await container.read(feedStatesProvider.notifier).refresh();
    container.dispose();

    web.onSend = null;
    container = plain();
    addTearDown(container.dispose);
    final states = container.read(feedStatesProvider.notifier);
    await states.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(web.asked, hasLength(1), reason: 'It is not 6 hours old');
    expect(container.read(feedEventsProvider), hasLength(2));

    clock.advance(const Duration(hours: 7));
    await states.refresh();
    expect(web.asked, hasLength(2));
    final state = container.read(feedStatesProvider)['f']!;
    expect(state.problem, 'You are offline.');
    expect(state.events, hasLength(2));

    web.onSend = (_, _, _, _) => WebAnswer(200, utf8.encode('<html>'));
    await states.refresh(all: true);
    expect(
      container.read(feedStatesProvider)['f']!.problem,
      'There is no calendar file at this link.',
    );
    expect(container.read(feedEventsProvider), hasLength(2));
  });

  testWidgets('an export has events, weekly blocks and reviews', (
    tester,
  ) async {
    fillStore(store);
    await open(tester);
    await press(tester, 'Files');
    await press(tester, 'Export');
    await press(tester, 'Next month');
    await press(tester, 'Planned reviews');
    await tester.choose('Export calendar');
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    final text = utf8.decode(files.saved['borrd calendar.ics']!);
    expect(text, contains('RRULE:FREQ=WEEKLY'));
    expect(text, contains('SUMMARY:Reviews · '));
    expect(find.textContaining('Saved.'), findsOneWidget);
  });

  testWidgets('all three parts fit everywhere', (tester) async {
    fillStore(store);
    store.commit('m', [
      const Change.set('feed', 'f', {
        'name': 'University timetable of the summer term',
        'url': 'https://a.b/c.ics',
      }),
    ]);
    useStore(store, clock: clock);
    for (final tab in ['Import', 'Subscribe', 'Export']) {
      await expectNoOverflowEverywhere(
        tester,
        (_) => appPage('calendar'),
        after: () async {
          await press(tester, 'Files');
          await press(tester, tab);
        },
      );
    }
  });
}
