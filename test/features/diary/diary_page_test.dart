import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/lock.dart';
import 'package:borrd/shell/registry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/lock.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import 'helpers.dart';

void main() {
  late FakeClock clock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock, device: 'this-device');
  });
  tearDown(() => store.close());

  Future<void> show(WidgetTester tester, {Object? args}) =>
      pumpAt(tester, diaryPage(args), store: store, clock: clock);

  testWidgets('a mood is saved, shown and cleared', (tester) async {
    await show(tester);
    expect(find.textContaining('No entries yet'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Mood: good'));
    await tester.pump();
    expect(store.get('diary', 'diary:$today')!.fields['mood'], 4);
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('Open now · Only a mood'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.bySemanticsLabel('Mood: good').first);
    await tester.pump();
    expect(store.get('diary', 'diary:$today')!.fields['mood'], isNull);
  });

  testWidgets('a double tap on a mood sets it, two taps clear it', (
    tester,
  ) async {
    await show(tester);
    final good = tester.getCenter(find.bySemanticsLabel('Mood: good'));
    Future<int?> tapTwice(int apart) async {
      await tester.tapAt(good);
      await tester.pump(Duration(milliseconds: apart));
      await tester.tapAt(good);
      await tester.pump(const Duration(seconds: 1));
      return store.get('diary', 'diary:$today')!.fields['mood'] as int?;
    }

    expect(await tapTwice(120), 4);
    // Clears it, and sets it again.
    expect(await tapTwice(350), 4);
    expect(await tapTwice(120), isNull);
    // Another mood is no repetition.
    await tester.tapAt(good);
    await tester.tap(find.bySemanticsLabel('Mood: bad'));
    await tester.pump();
    expect(store.get('diary', 'diary:$today')!.fields['mood'], 2);
  });

  testWidgets('unlocking returns to the day that was open', (tester) async {
    await pumpAt(
      tester,
      appPage('diary', args: today.addDays(-3)),
      store: store,
      clock: clock,
      overrides: [lockedPages, ...FakeSystem(clock).overrides()],
    );
    await tester.tap(find.bySemanticsLabel('Day before'));
    await tester.pump();
    await tester.enterText(entryField, 'Tuesday');
    final hidden = containerOf(tester).read(privateHiddenProvider.notifier);
    hidden.set(true);
    await tester.pumpAndSettle();
    expect(entryField, findsNothing);
    hidden.set(false);
    await tester.pumpAndSettle();
    expect(find.text('Tuesday 22 December'), findsOneWidget);
    expect(shownText(tester), 'Tuesday');
  });

  testWidgets('lists entries, with their text only when previews are on', (
    tester,
  ) async {
    writeEntry(store, 'Secret words here', day: today.addDays(-3), mood: 2);
    await show(tester);
    expect(find.text('1 entry'), findsOneWidget);
    expect(find.text('3 words'), findsOneWidget);
    expect(find.textContaining('Secret'), findsNothing);
    final container = containerOf(tester);
    container
        .read(settingsRepoProvider)
        .save(
          container.read(settingsProvider).copyWith(diaryPreviews: true),
          message: 'test',
        );
    await tester.pump();
    expect(find.text('Secret words here'), findsOneWidget);
    await tester.ensureVisible(find.text('Wed 23 Dec'));
    await tester.tap(find.text('Wed 23 Dec'));
    await tester.pumpAndSettle();
    expect(find.text('Wednesday 23 December'), findsOneWidget);
    expect(shownText(tester), 'Secret words here');
  });

  testWidgets('opens the day it is given', (tester) async {
    await show(tester, args: Day(2025, 3, 1));
    expect(find.text('Saturday 1 March 2025'), findsOneWidget);
  });

  testWidgets('links the sessions and events of that day only', (tester) async {
    Change event(String id, String title, DateTime at) =>
        Change.set('event', id, {
          'title': title,
          'start': at.toUtc().toIso8601String(),
          'end': at.add(const Duration(hours: 1)).toUtc().toIso8601String(),
        });
    store.commit('test', [
      event('a', 'Lab', DateTime(2026, 12, 26, 9)),
      event('b', 'Yesterday', DateTime(2026, 12, 25, 23)),
      event('c', 'Night train', DateTime(2026, 12, 25, 23, 30)),
      Change.set('session', 's', {
        'topicId': 'gone',
        'minutes': 45,
        'at': DateTime(2026, 12, 26, 8).toUtc().toIso8601String(),
      }),
    ]);
    await show(tester);
    expect(find.text('1 study session, 2 events'), findsOneWidget);
    expect(find.text('Studied a deleted topic'), findsOneWidget);
    expect(find.text('Lab'), findsOneWidget);
    expect(find.text('Night train'), findsOneWidget);
    expect(find.text('Yesterday'), findsNothing);
  });

  testWidgets('fits while empty', (tester) async {
    useStore(store, clock: clock);
    await expectNoOverflowEverywhere(tester, (_) => diaryPage());
  });

  testWidgets('fits with long texts and a conflict', (tester) async {
    final long = 'A long line about thermodynamics and other matters ' * 6;
    writeEntry(store, 'Start');
    final other = otherDevice(store, clock);
    writeEntry(store, long, mood: 5);
    writeEntry(other, '$long different');
    sync(other, store);
    for (var i = 1; i < 16; i++) {
      writeEntry(store, long, day: today.addDays(-i * 30), mood: i % 5 + 1);
    }
    store.commit('test', [
      const Change.set('settings', 'settings', {'diaryPreviews': true}),
      Change.set('event', 'e', {
        'title': '${'x' * 40} ${'long title ' * 5}',
        'start': testTime.toUtc().toIso8601String(),
      }),
    ]);
    useStore(store, clock: clock);
    await expectNoOverflowEverywhere(tester, (_) => diaryPage());
  });
}
