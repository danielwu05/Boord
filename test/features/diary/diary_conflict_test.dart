import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_drafts.dart';
import 'package:borrd/features/diary/diary_journal.dart';
import 'package:borrd/features/diary/diary_today.dart';
import 'package:borrd/shell/registry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import 'helpers.dart';

void main() {
  late FakeClock clock;
  late Store store, other;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock, device: 'this-device');
  });
  tearDown(() => store.close());

  Future<void> show(WidgetTester tester) async {
    await pumpAt(tester, diaryPage(), store: store, clock: clock);
    await tester.pump();
  }

  /// The page is open with unsaved text when a sync brings another one.
  Future<void> meet(WidgetTester tester) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    await show(tester);
    await tester.enterText(entryField, 'Start\nmine');
    clock.advance(const Duration(minutes: 1));
    writeEntry(other, 'Start\ntheirs');
    sync(other, store);
    await tester.pump();
    await tester.pump();
  }

  List<Object?> versions() => [
    for (final version in store.conflicts().single.versions) version.value,
  ];

  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> typeOn(WidgetTester tester) async {
    final text = '${shownText(tester)}\nand on';
    await tester.enterText(entryField, text);
    await tester.pump(DiaryDrafts.commitAfter);
    expect(store.conflicts(), isEmpty);
    expect(committed(store), text);
  }

  testWidgets('typing stays, and both texts become a conflict', (tester) async {
    await meet(tester);
    expect(shownText(tester), 'Start\nmine');
    expect(versions(), unorderedEquals(['Start\nmine', 'Start\ntheirs']));
    expect(find.text('Start\ntheirs'), findsOneWidget);
    expect(find.textContaining('Another device (beef)'), findsOneWidget);
    expect(find.text('This device, Sat 26 Dec, 10:01'), findsOneWidget);
  });

  testWidgets('two more saves keep the other text; then joining', (
    tester,
  ) async {
    await meet(tester);
    for (final text in ['Start\nmine 1', 'Start\nmine 2']) {
      await tester.enterText(entryField, text);
      await tester.pump(DiaryDrafts.commitAfter);
      expect(versions(), unorderedEquals([text, 'Start\ntheirs']));
    }
    await press(tester, find.text('Join the texts'));
    expect(store.conflicts(), isEmpty);
    final lines = shownText(tester).split('\n');
    expect(lines, unorderedEquals(['Start', 'mine 2', 'theirs']));
    expect(committed(store), shownText(tester));
    expect(find.text('Join the texts'), findsNothing);
    sync(store, other);
    expect(other.conflicts(), isEmpty);
    expect(committed(other), committed(store));
    await typeOn(tester);
  });

  testWidgets('keeping the other one leaves mine in the history', (
    tester,
  ) async {
    await meet(tester);
    await tester.enterText(entryField, 'Start\nmine, typed on');
    await press(tester, find.text('Keep this one').last);
    expect(shownText(tester), 'Start\ntheirs');
    expect(committed(store), 'Start\ntheirs');
    expect(store.conflicts(), isEmpty);
    expect([
      for (final commit in store.history(type: 'diary'))
        for (final op in commit.ops) op.value,
    ], contains('Start\nmine, typed on'));
    await typeOn(tester);
  });

  testWidgets('keeping mine', (tester) async {
    await meet(tester);
    await press(tester, find.text('Keep this one').first);
    expect(shownText(tester), 'Start\nmine');
    expect(committed(store), 'Start\nmine');
    expect(store.conflicts(), isEmpty);
    await typeOn(tester);
  });

  testWidgets('the first texts of a new day are both kept', (tester) async {
    other = otherDevice(store, clock);
    await show(tester);
    await tester.enterText(entryField, 'mine');
    writeEntry(other, 'theirs');
    sync(other, store);
    await tester.pump();
    await tester.pump();
    expect(versions(), unorderedEquals(['mine', 'theirs']));
  });

  testWidgets('typing in an entry with a conflict does not end it', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    writeEntry(store, 'A');
    clock.advance(const Duration(minutes: 1));
    writeEntry(other, 'B');
    sync(other, store);
    await show(tester);
    expect(find.text('Join the texts'), findsOneWidget);
    expect(shownText(tester), 'B');
    expect(find.text('A'), findsOneWidget);
    await tester.enterText(entryField, 'B2');
    await tester.pump(DiaryDrafts.commitAfter);
    expect(versions(), unorderedEquals(['A', 'B2']));
  });

  testWidgets('an open entry without new text follows the other device', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    await show(tester);
    writeEntry(other, 'Start and more');
    sync(other, store);
    await tester.pump();
    await tester.pump();
    expect(shownText(tester), 'Start and more');
    expect(store.conflicts(), isEmpty);
    await typeOn(tester);
  });

  testWidgets('a sync while the app is locked is followed afterwards', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    await pumpAt(
      tester,
      ValueListenableBuilder(
        valueListenable: locked,
        // As the lock does it.
        builder: (_, locked, child) => Offstage(
          offstage: locked,
          child: TickerMode(enabled: !locked, child: child!),
        ),
        child: diaryPage(),
      ),
      store: store,
      clock: clock,
    );
    locked.value = true;
    await tester.pump();
    writeEntry(other, 'Start\ntheirs');
    sync(other, store);
    await tester.pump();
    await tester.pump();
    locked.value = false;
    await tester.pump();
    await tester.pump();
    expect(shownText(tester), 'Start\ntheirs');
    await typeOn(tester);
  });

  testWidgets('a sync while the app is locked keeps unsaved text', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    await pumpAt(
      tester,
      ValueListenableBuilder(
        valueListenable: locked,
        builder: (_, locked, child) => Offstage(
          offstage: locked,
          child: TickerMode(enabled: !locked, child: child!),
        ),
        child: diaryPage(),
      ),
      store: store,
      clock: clock,
    );
    await tester.enterText(entryField, 'Start\nmine');
    locked.value = true;
    await tester.pump();
    writeEntry(other, 'Start\ntheirs');
    sync(other, store);
    await tester.pump(DiaryDrafts.commitAfter);
    locked.value = false;
    await tester.pump();
    await tester.pump();
    expect(shownText(tester), 'Start\nmine');
    expect(versions(), unorderedEquals(['Start\nmine', 'Start\ntheirs']));
  });

  testWidgets('a conflict with an empty newest version stays in sight', (
    tester,
  ) async {
    writeEntry(store, 'Start', day: today.addDays(-2));
    other = otherDevice(store, clock);
    writeEntry(store, 'We discussed entropy', day: today.addDays(-2));
    clock.advance(const Duration(minutes: 1));
    writeEntry(other, '', day: today.addDays(-2));
    sync(other, store);
    await show(tester);
    expect(find.text('Thu 24 Dec'), findsOneWidget);
    expect(find.text('Two versions'), findsOneWidget);
    final sub = containerOf(tester)
        .listen(searchProvider('entropy'), (_, _) {});
    addTearDown(sub.close);
    expect(sub.read().single.args, today.addDays(-2));
    await pumpAt(tester, const DiaryBlock(), store: store, clock: clock);
    await tester.tap(find.text('Choose'));
    await tester.pump();
    expect(currentVisit(tester).args, today.addDays(-2));
  });

  testWidgets('a newer text does not replace a committed one on screen', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    await show(tester);
    await tester.enterText(entryField, 'Start\nmine');
    await tester.pump(DiaryDrafts.commitAfter);
    clock.advance(const Duration(minutes: 1));
    writeEntry(other, 'Start\ntheirs');
    sync(other, store);
    await tester.pump();
    await tester.pump();
    expect(shownText(tester), 'Start\nmine');
    expect(find.text('Start\ntheirs'), findsOneWidget);
    await tester.enterText(entryField, 'Start\nmine 2');
    await tester.pump(DiaryDrafts.commitAfter);
    expect(versions(), unorderedEquals(['Start\nmine 2', 'Start\ntheirs']));
  });

  testWidgets('a choice keeps a text that arrived after it was shown', (
    tester,
  ) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    final third = Store.memory(clock: clock, device: 'third-device')
      ..applyRemote(store.commitsSince({}));
    addTearDown(third.close);
    writeEntry(store, 'mine');
    writeEntry(other, 'theirs');
    sync(other, store);
    await show(tester);
    final drafts = containerOf(tester).read(diaryDraftsProvider.notifier);
    final seen = drafts.conflictOf(today)!;
    writeEntry(third, 'unseen');
    sync(third, store);
    expect(drafts.settle(today, seen, 'mine', message: 'Kept'), isTrue);
    await tester.pump();
    expect(versions(), unorderedEquals(['mine', 'unseen']));
  });

  testWidgets('a crash before a sync still ends in a conflict', (tester) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    store.setDeviceValue(
      DiaryJournal.key,
      '{"2026-12-26":{"base":"Start","text":"mine"}}',
    );
    writeEntry(other, 'theirs');
    sync(other, store);
    await show(tester);
    expect(versions(), unorderedEquals(['mine', 'theirs']));
  });

  testWidgets('a failed choice keeps every text', (tester) async {
    writeEntry(store, 'Start');
    other = otherDevice(store, clock);
    writeEntry(store, 'A');
    writeEntry(other, 'B');
    sync(other, store);
    final failing = FailingStore(store);
    await pumpAt(tester, diaryPage(), store: failing, clock: clock);
    failing.failing = true;
    await press(tester, find.text('Keep this one').last);
    expect(find.textContaining('Could not save your choice'), findsOneWidget);
    expect(versions(), unorderedEquals(['A', 'B']));
  });
}
