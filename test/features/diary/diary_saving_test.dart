import 'dart:ui' show AppExitResponse;

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_drafts.dart';
import 'package:borrd/features/diary/diary_journal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'helpers.dart';

const second = Duration(seconds: 1);

void main() {
  late FakeClock clock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock, device: 'this-device');
  });
  tearDown(() => store.close());

  Future<void> show(WidgetTester tester, {Store? using}) =>
      pumpAt(tester, diaryPage(), store: using ?? store, clock: clock);

  int commits() => store.history(type: 'diary').length;

  void resumeAfter(WidgetTester tester) => addTearDown(
    () => tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );

  group('Saving', () {
    testWidgets('text is on disk a second after typing stops', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'Dear diary');
      await tester.pump(const Duration(milliseconds: 900));
      expect(store.deviceValue(DiaryJournal.key), isNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(store.deviceValue(DiaryJournal.key), contains('Dear diary'));
    });

    testWidgets('text survives a crash and is then committed', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'Dear diary');
      await tester.pump(second);
      // A copy of the file as it was at the crash.
      final other = Store.memory(clock: clock);
      addTearDown(other.close);
      other.setDeviceValue(
        DiaryJournal.key,
        store.deviceValue(DiaryJournal.key),
      );
      await show(tester, using: other);
      await tester.pump();
      expect(shownText(tester), 'Dear diary');
      expect(committed(other), 'Dear diary');
      expect(other.deviceValue(DiaryJournal.key), isNull);
    });

    testWidgets('pauses do not each add a commit', (tester) async {
      await show(tester);
      for (var i = 1; i <= 20; i++) {
        await tester.enterText(entryField, 'text $i');
        await tester.pump(const Duration(seconds: 2));
      }
      expect(commits(), 0);
      await tester.pump(DiaryDrafts.commitAfter);
      expect(commits(), 1);
      expect(committed(store), 'text 20');
    });

    testWidgets('closing the app saves text typed just before', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'Last words');
      await tester.pumpWidget(const SizedBox());
      await show(tester);
      await tester.pump();
      expect(shownText(tester), 'Last words');
      expect(committed(store), 'Last words');
    });

    testWidgets('leaving the page saves at once', (tester) async {
      final on = ValueNotifier(true);
      addTearDown(on.dispose);
      await pumpAt(
        tester,
        ValueListenableBuilder(
          valueListenable: on,
          builder: (_, on, _) => on ? diaryPage() : const SizedBox(),
        ),
        store: store,
        clock: clock,
      );
      await tester.enterText(entryField, 'On to the calendar');
      on.value = false;
      await tester.pump();
      expect(committed(store), 'On to the calendar');
    });

    testWidgets('switching the day saves at once, and back again', (
      tester,
    ) async {
      await show(tester);
      await tester.enterText(entryField, 'Saturday');
      await tester.tap(find.bySemanticsLabel('Day before'));
      await tester.pump();
      expect(committed(store), 'Saturday');
      expect(shownText(tester), '');
      await tester.enterText(entryField, 'Friday');
      await tester.tap(find.bySemanticsLabel('Day after'));
      await tester.pump();
      expect(committed(store, today.addDays(-1)), 'Friday');
      expect(shownText(tester), 'Saturday');
    });

    for (final state in [AppLifecycleState.hidden, AppLifecycleState.paused]) {
      testWidgets('the app being ${state.name} saves at once', (tester) async {
        resumeAfter(tester);
        await show(tester);
        await tester.enterText(entryField, 'In the background');
        tester.binding.handleAppLifecycleStateChanged(state);
        expect(committed(store), 'In the background');
      });
    }

    testWidgets('another window in front keeps the text without a commit', (
      tester,
    ) async {
      resumeAfter(tester);
      await show(tester);
      await tester.enterText(entryField, 'Looking something up');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(store.deviceValue(DiaryJournal.key), contains('Looking'));
      expect(commits(), 0);
    });

    testWidgets('closing the window saves first', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'Bye');
      expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
      expect(committed(store), 'Bye');
    });

    testWidgets('leaving the text field commits', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'Then a dialog');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      expect(committed(store), 'Then a dialog');
    });

    testWidgets('saving leaves the cursor and the text alone', (tester) async {
      await show(tester);
      await tester.enterText(entryField, 'one three');
      final controller = tester.widget<EditableText>(entryField).controller;
      controller.selection = const TextSelection.collapsed(offset: 4);
      await tester.pump(DiaryDrafts.commitAfter);
      expect(committed(store), 'one three');
      expect(controller.text, 'one three');
      expect(controller.selection.baseOffset, 4);
    });

    testWidgets('writing past midnight stays in the same entry', (
      tester,
    ) async {
      clock.current = DateTime(2026, 12, 26, 23, 59, 30);
      await show(tester);
      await tester.enterText(entryField, 'Late');
      clock.advance(const Duration(minutes: 2));
      await tester.pump(const Duration(minutes: 2));
      expect(containerOf(tester).read(todayProvider), Day(2026, 12, 27));
      await tester.enterText(entryField, 'Late, and later');
      await tester.pump(DiaryDrafts.commitAfter);
      expect(committed(store), 'Late, and later');
      expect(committed(store, Day(2026, 12, 27)), isNull);
      await tester.tap(find.text('Today'));
      await tester.pump();
      expect(find.text('Sunday 27 December'), findsOneWidget);
    });

    testWidgets('clearing a text is saved too', (tester) async {
      writeEntry(store, 'Old');
      await show(tester);
      await tester.enterText(entryField, '');
      await tester.pumpWidget(const SizedBox());
      await show(tester);
      await tester.pump();
      expect(shownText(tester), '');
      expect(committed(store), '');
    });
  });

  group('A failed save', () {
    late FailingStore failing;
    setUp(() => failing = FailingStore(store));

    testWidgets('keeps the text, says so and tries again', (tester) async {
      await show(tester, using: failing);
      failing.failing = true;
      await tester.enterText(entryField, 'Precious');
      await tester.pump(second);
      expect(find.textContaining('Could not save this text'), findsOneWidget);
      expect(shownText(tester), 'Precious');
      failing.failing = false;
      await tester.pump(DiaryDrafts.retryAfter);
      expect(find.textContaining('Could not save'), findsNothing);
      expect(committed(store), 'Precious');
    });

    testWidgets('outlasts switching days', (tester) async {
      await show(tester, using: failing);
      failing.failing = true;
      await tester.enterText(entryField, 'Precious');
      await tester.tap(find.bySemanticsLabel('Day before'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('for Sat 26 Dec'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Day after'));
      await tester.pump();
      expect(shownText(tester), 'Precious');
      failing.failing = false;
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(committed(store), 'Precious');
    });

    testWidgets('stops the window from closing, but only once', (tester) async {
      await show(tester, using: failing);
      failing.failing = true;
      await tester.enterText(entryField, 'Precious');
      Future<AppExitResponse> exit() => tester.binding.handleRequestAppExit();
      expect(await exit(), AppExitResponse.cancel);
      await tester.pump();
      expect(find.textContaining('Could not save this text'), findsOneWidget);
      expect(await exit(), AppExitResponse.exit);
    });

    testWidgets('stops the window again after a save worked in between', (
      tester,
    ) async {
      await show(tester, using: failing);
      Future<AppExitResponse> exit() => tester.binding.handleRequestAppExit();
      failing.failing = true;
      await tester.enterText(entryField, 'Precious');
      expect(await exit(), AppExitResponse.cancel);
      failing.failing = false;
      await tester.pump(DiaryDrafts.retryAfter);
      expect(committed(store), 'Precious');
      failing.failing = true;
      await tester.enterText(entryField, 'Precious too');
      expect(await exit(), AppExitResponse.cancel);
    });

    testWidgets('to the history leaves the text on the device', (tester) async {
      await show(tester, using: failing);
      failing.failingCommits = true;
      await tester.enterText(entryField, 'Precious');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      expect(store.deviceValue(DiaryJournal.key), contains('Precious'));
      expect(commits(), 0);
      failing.failingCommits = false;
      await tester.pump(DiaryDrafts.retryAfter);
      expect(committed(store), 'Precious');
    });

    testWidgets('and a note that fails too do not drop the text', (
      tester,
    ) async {
      await show(tester, using: failing);
      failing.failing = true;
      await tester.enterText(entryField, 'Precious');
      await tester.tap(find.bySemanticsLabel('Day before'));
      await tester.pump();
      final drafts = containerOf(tester).read(diaryDraftsProvider.notifier);
      expect(drafts.append(today, 'A note'), isFalse);
      expect(drafts.textOf(today), 'Precious');
      failing.failing = false;
      await tester.pump(DiaryDrafts.retryAfter);
      expect(committed(store), 'Precious');
    });

    testWidgets('of the mood says so', (tester) async {
      await show(tester, using: failing);
      failing.failing = true;
      await tester.tap(find.bySemanticsLabel('Mood: good'));
      await tester.pump();
      expect(find.textContaining('Could not save the mood'), findsOneWidget);
    });
  });
}
