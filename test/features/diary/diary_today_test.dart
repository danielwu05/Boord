import 'dart:ui' show AppExitResponse;

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_module.dart';
import 'package:borrd/features/diary/diary_search.dart';
import 'package:borrd/features/diary/diary_today.dart';
import 'package:borrd/features/diary/quick_note.dart';
import 'package:borrd/shell/lock.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/lock.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import 'helpers.dart';

Widget _scroll(Widget child) =>
    SingleChildScrollView(padding: const EdgeInsets.all(14), child: child);

void main() {
  late FakeClock clock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
  });
  tearDown(() => store.close());

  final noteField = find.descendant(
    of: find.byType(NoteBlock),
    matching: find.byType(EditableText),
  );

  Future<void> show(WidgetTester tester, Widget child, {Store? using}) =>
      pumpAt(tester, _scroll(child), store: using ?? store, clock: clock);

  void previewsOn() => store.commit('test', [
    const Change.set('settings', 'settings', {'diaryPreviews': true}),
  ]);

  group('Quick note', () {
    testWidgets('is added to the end of the entry', (tester) async {
      writeEntry(store, 'Morning', mood: 3);
      await show(tester, const NoteBlock());
      await tester.enterText(noteField, 'Bought milk');
      await tester.pump(const Duration(seconds: 1));
      expect(store.deviceValue(QuickNote.journalKey), contains('milk'));
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(committed(store), 'Morning\nBought milk');
      expect(shownText(tester), '');
      expect(find.text("Saved to today's diary entry"), findsOneWidget);
      expect(store.deviceValue(QuickNote.journalKey), isNull);
    });

    testWidgets('can be added when it starts with a space', (tester) async {
      await show(tester, const NoteBlock());
      await tester.enterText(noteField, ' ');
      await tester.pump();
      await tester.enterText(noteField, ' Milk');
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(committed(store), ' Milk');
    });

    testWidgets('joins unsaved text of the same day', (tester) async {
      await show(tester, Column(children: [const NoteBlock(), diaryPage()]));
      final entry = entryField.last;
      await tester.enterText(noteField, 'A note');
      await tester.enterText(entry, 'Half a sentence');
      await tester.pump();
      expect(committed(store), isNull);
      containerOf(tester).read(quickNoteProvider.notifier).add();
      await tester.pump();
      expect(committed(store), 'Half a sentence\nA note');
      final controller = tester.widget<EditableText>(entry).controller;
      expect(controller.text, 'Half a sentence\nA note');
      expect(controller.selection.baseOffset, 'Half a sentence'.length);
    });

    testWidgets('is added when Today is left', (tester) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await show(
        tester,
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, on, _) => on ? const NoteBlock() : const SizedBox(),
        ),
      );
      await tester.enterText(noteField, 'Unfinished');
      shown.value = false;
      await tester.pump();
      expect(committed(store), 'Unfinished');
    });

    group('while the diary is locked', () {
      late ProviderContainer container;
      late ValueNotifier<String> page;

      Future<void> half(WidgetTester tester) async {
        page = ValueNotifier('today');
        addTearDown(page.dispose);
        await pumpAt(
          tester,
          ValueListenableBuilder(
            valueListenable: page,
            builder: (_, page, _) => appPage(page),
          ),
          store: store,
          clock: clock,
          overrides: [lockedPages, ...FakeSystem(clock).overrides()],
        );
        container = containerOf(tester);
        await tester.pumpAndSettle();
        await tester.ensureVisible(noteField);
        await tester.enterText(noteField, 'Half a');
      }

      Future<void> lock(WidgetTester tester, bool on) async {
        container.read(privateHiddenProvider.notifier).set(on);
        await tester.pumpAndSettle();
      }

      testWidgets('stays a draft, however often', (tester) async {
        await half(tester);
        for (var i = 0; i < 3; i++) {
          await lock(tester, true);
          expect(find.textContaining('Half a'), findsNothing);
          expect(noteField, findsNothing);
          expect(committed(store), isNull);
          // Safe if the app is killed now.
          expect(store.deviceValue(QuickNote.journalKey), contains('Half a'));
          await lock(tester, false);
          expect(
            tester.widget<EditableText>(noteField).controller.text,
            'Half a',
          );
        }
        await tester.ensureVisible(find.text('Add'));
        await tester.tap(find.text('Add'));
        await tester.pump();
        expect(committed(store), 'Half a');
      });

      testWidgets('is in the entry when the diary is opened next', (
        tester,
      ) async {
        await half(tester);
        await lock(tester, true);
        page.value = 'diary';
        await tester.pumpAndSettle();
        expect(find.textContaining('Half a'), findsNothing);
        await lock(tester, false);
        expect(shownText(tester), 'Half a');
        expect(committed(store), 'Half a');
      });
    });

    testWidgets('comes back after a crash', (tester) async {
      await show(tester, const NoteBlock());
      await tester.enterText(noteField, 'Unfinished');
      await tester.pump(const Duration(seconds: 1));
      final other = Store.memory(clock: clock)
        ..setDeviceValue(
          QuickNote.journalKey,
          store.deviceValue(QuickNote.journalKey),
        );
      addTearDown(other.close);
      await show(tester, const NoteBlock(), using: other);
      expect(shownText(tester), 'Unfinished');
      expect(committed(other), isNull);
    });

    testWidgets('is kept when the app is no longer in front', (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await show(tester, const NoteBlock());
      await tester.enterText(noteField, 'Unfinished');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(store.deviceValue(QuickNote.journalKey), contains('Unfinished'));
    });

    testWidgets('left by a crash is in the entry when the diary opens', (
      tester,
    ) async {
      store.setDeviceValue(
        QuickNote.journalKey,
        '{"day":"2026-12-26","text":"Left"}',
      );
      await pumpAt(tester, diaryPage(), store: store, clock: clock);
      await tester.pump();
      expect(shownText(tester), 'Left');
      expect(committed(store), 'Left');
    });

    testWidgets('belongs to the day it was begun on', (tester) async {
      clock.current = DateTime(2026, 12, 26, 23, 59, 30);
      await show(tester, const NoteBlock());
      await tester.enterText(noteField, 'Late');
      clock.advance(const Duration(minutes: 2));
      await tester.pump(const Duration(minutes: 2));
      expect(
        find.text('Goes to the diary entry of Sat 26 Dec'),
        findsOneWidget,
      );
      await tester.enterText(noteField, 'Late, and later');
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(committed(store), 'Late, and later');
      expect(committed(store, Day(2026, 12, 27)), isNull);
    });

    testWidgets('stops the window from closing, once after each failure', (
      tester,
    ) async {
      final failing = FailingStore(store);
      await show(tester, const NoteBlock(), using: failing);
      Future<AppExitResponse> exit() => tester.binding.handleRequestAppExit();
      failing.failing = true;
      await tester.enterText(noteField, 'Precious');
      expect(await exit(), AppExitResponse.cancel);
      await tester.pump();
      expect(find.textContaining('Could not save this note'), findsOneWidget);
      expect(await exit(), AppExitResponse.exit);
      failing.failing = false;
      await tester.enterText(noteField, 'Precious 2');
      await tester.pump(const Duration(seconds: 1));
      failing.failing = true;
      await tester.enterText(noteField, 'Precious 3');
      expect(await exit(), AppExitResponse.cancel);
    });

    testWidgets('stays, once, when it cannot be saved', (tester) async {
      final failing = FailingStore(store);
      await show(tester, const NoteBlock(), using: failing);
      await tester.enterText(noteField, 'Precious');
      await tester.pump();
      failing.failing = true;
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(shownText(tester), 'Precious');
      expect(find.textContaining('Could not save this note'), findsOneWidget);
      failing.failing = false;
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(committed(store), 'Precious');
    });
  });

  testWidgets('the diary block sets the mood and hides the text', (
    tester,
  ) async {
    writeEntry(store, 'Secret words');
    await show(tester, const DiaryBlock());
    expect(find.text('1 entry'), findsOneWidget);
    expect(find.text('2 words'), findsOneWidget);
    expect(find.textContaining('Secret'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Mood: very good'));
    await tester.pump();
    expect(store.get('diary', 'diary:$today')!.fields['mood'], 5);
  });

  testWidgets('the diary block shows the text when previews are on', (
    tester,
  ) async {
    writeEntry(store, 'Secret words');
    previewsOn();
    await show(tester, const DiaryBlock());
    expect(find.text('Secret words'), findsOneWidget);
  });

  testWidgets('blocks fit', (tester) async {
    useStore(store, clock: clock);
    Widget blocks(BuildContext _) => _scroll(
      const Column(spacing: 14, children: [DiaryBlock(), NoteBlock()]),
    );
    await expectNoOverflowEverywhere(tester, blocks);
    writeEntry(store, 'Start');
    final other = otherDevice(store, clock);
    writeEntry(store, 'A very long text ' * 30);
    writeEntry(other, 'B');
    sync(other, store);
    previewsOn();
    await expectNoOverflowEverywhere(tester, blocks);
  });

  testWidgets('search finds entries, and everything is private', (
    tester,
  ) async {
    writeEntry(store, 'We discussed entropy');
    await show(tester, const SizedBox());
    final container = containerOf(tester);
    List<SearchHit> search(String query) {
      final sub = container.listen(searchProvider(query), (_, _) {});
      addTearDown(sub.close);
      return [
        for (final hit in sub.read())
          if (hit.pageId == 'diary') hit,
      ];
    }

    final hit = search('ENTROPY').single;
    expect(hit.args, today);
    expect(hit.title, 'Entry · Sat 26 Dec');
    expect(hit.sub, isNull);
    expect(search('').single.kind, SearchHit.actions);
    // The texts are prepared once, not for each letter.
    final first = container.listen(searchProvider('e'), (_, _) {});
    final ready = container.read(searchableDiaryProvider);
    container.listen(searchProvider('en'), (_, _) {});
    first.close();
    await tester.pump();
    expect(container.read(searchableDiaryProvider), same(ready));
    const module = DiaryModule();
    expect(module.pages.every((page) => page.private), isTrue);
    expect(module.todayBlocks.every((block) => block.private), isTrue);
    container.read(privateHiddenProvider.notifier).set(true);
    expect(search('entropy'), isEmpty);
    expect(search(''), isEmpty);
  });
}
