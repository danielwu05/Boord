import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/quick_capture.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/sort_dialog.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

void main() {
  late Store store;
  late FakeClock clock;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
  });

  Future<ProviderContainer> show(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
  }) async {
    await pumpAt(
      tester,
      const Shell(),
      size: size,
      store: store,
      clock: clock,
      textScale: textScale,
      overrides: [modulesProvider.overrideWithValue(testModules)],
    );
    return containerOf(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(Field)).first,
    matching: find.byType(EditableText),
  );

  Future<void> write(WidgetTester tester, String label, String text) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), text);
    await tester.pumpAndSettle();
  }

  String written(WidgetTester tester, String label) =>
      tester.widget<EditableText>(field(label)).controller.text;

  /// Captures [text] and opens it for sorting.
  Future<ProviderContainer> capture(
    WidgetTester tester,
    String text, {
    String? kind,
  }) async {
    final container = await show(tester);
    await tapLabel(tester, 'Quick capture');
    if (kind != null) await tapText(tester, kind);
    await tester.enterText(find.byType(EditableText), text);
    await tester.pumpAndSettle();
    await tapText(tester, 'Save to inbox');
    return container;
  }

  Future<ProviderContainer> sort(
    WidgetTester tester,
    String text, {
    String? kind,
  }) async {
    final container = await capture(tester, text, kind: kind);
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(ListRow), matching: find.text(text)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sort this item'), findsOneWidget);
    return container;
  }

  group('capture', () {
    testWidgets('pasted lines keep their words apart', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': 'Read chapter 3\r\nand 4'}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final container = await show(tester);
      await tapLabel(tester, 'Quick capture');
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyV,
      );
      await tapText(tester, 'Save to inbox');
      expect(
        container.read(inboxItemsProvider).single.text,
        'Read chapter 3 and 4',
      );
    });

    for (final (text, chip, kind) in [
      ('Read chapter 3', null, CaptureKind.task),
      ('Lab tomorrow 15:00', null, CaptureKind.task),
      ('Algebra 45 min', null, CaptureKind.task),
      ('Entropy :: Disorder', null, CaptureKind.card),
      ('Lab tomorrow 15:00', 'Note', CaptureKind.event),
      ('Algebra 45 min', 'Note', CaptureKind.session),
      ('An idea', 'Note', CaptureKind.note),
      ('A good day', 'Diary', CaptureKind.diary),
    ]) {
      testWidgets('"$text" with ${chip ?? 'Task'} is a ${kind.name}', (
        tester,
      ) async {
        final container = await capture(tester, text, kind: chip);
        final item = container.read(inboxItemsProvider).single;
        expect((item.text, item.kind), (text, kind));
        expect(
          find.text('Saved as ${captureKindName(kind).toLowerCase()}'),
          findsOneWidget,
        );
        expect(find.byType(EditableText), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          isEmpty,
        );
      });
    }

    testWidgets('Enter saves, and nothing is saved without text', (
      tester,
    ) async {
      final container = await show(tester);
      await tapLabel(tester, 'Quick capture');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(inboxItemsProvider), isEmpty);
      await tester.enterText(find.byType(EditableText), 'One');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(inboxItemsProvider), hasLength(1));
    });

    testWidgets('unsaved text is still there after closing', (tester) async {
      await show(tester);
      await tapLabel(tester, 'Quick capture');
      await tapText(tester, 'Note');
      await tester.enterText(find.byType(EditableText), 'Half a thou');
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Half a thou'), findsNothing);
      await tapLabel(tester, 'Quick capture');
      expect(find.text('Half a thou'), findsOneWidget);
      await tapText(tester, 'Save to inbox');
      await press(tester, LogicalKeyboardKey.escape);
      await tapLabel(tester, 'Quick capture');
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
    });

    testWidgets('text that cannot be saved is kept', (tester) async {
      final container = await show(tester);
      await tapLabel(tester, 'Quick capture');
      await tester.enterText(find.byType(EditableText), 'Precious');
      await tester.pumpAndSettle();
      store.close();
      await tapText(tester, 'Save to inbox');
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(find.text('Precious'), findsOneWidget);
      expect(container.read(captureDraftProvider).text, 'Precious');
    });

    testWidgets('a diary draft moves to the inbox when the diary locks', (
      tester,
    ) async {
      final container = await show(tester);
      await tapLabel(tester, 'Quick capture');
      await tapText(tester, 'Diary');
      await tester.enterText(find.byType(EditableText), 'Very private');
      await tester.pumpAndSettle();
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Very private'), findsNothing);
      expect(
        find.text('Diary items show here once the diary is unlocked.'),
        findsOneWidget,
      );
      expect(container.read(inboxItemsProvider).single.text, 'Very private');
      container.read(privateHiddenProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(find.text('Very private'), findsOneWidget);
    });

    testWidgets('a long inbox opens in full, and clearing asks first', (
      tester,
    ) async {
      final container = await show(tester);
      for (var i = 1; i <= 9; i++) {
        container
            .read(inboxItemRepoProvider)
            .save(
              InboxItem(id: '', text: 'Item $i'),
              message: 'Test',
            );
      }
      await tapLabel(tester, 'Quick capture');
      expect(find.text('Item 9'), findsOneWidget);
      expect(find.text('Item 1'), findsNothing);
      await tapText(tester, 'Show all 9');
      expect(find.text('Item 1'), findsOneWidget);
      await tapText(tester, 'Clear');
      await tapText(tester, 'Cancel');
      expect(container.read(inboxItemsProvider), hasLength(9));
      await tapText(tester, 'Clear');
      await tapText(tester, 'Clear');
      expect(container.read(inboxItemsProvider), isEmpty);
    });
  });

  group('sorting', () {
    testWidgets('a task gets its day, keeps its time, in one commit', (
      tester,
    ) async {
      final container = await sort(tester, 'Call Ana tomorrow 15:00');
      final before = store.history().length;
      await tapText(tester, 'Create task');
      final task = container.read(tasksProvider).single;
      expect(task.title, 'Call Ana, 15:00');
      expect(task.due, Day(2026, 12, 27));
      expect(container.read(inboxItemsProvider), isEmpty);
      expect(store.history(), hasLength(before + 1));
      expect(find.text('Sort this item'), findsNothing);
    });

    testWidgets('closing leaves the item in the inbox', (tester) async {
      final container = await sort(tester, 'Read');
      await press(tester, LogicalKeyboardKey.escape);
      expect(container.read(inboxItemsProvider), hasLength(1));
      expect(container.read(tasksProvider), isEmpty);
    });

    testWidgets('"tomorrow" counts from when it was captured', (tester) async {
      await capture(tester, 'Lab tomorrow 15:00', kind: 'Note');
      clock.advance(const Duration(days: 10));
      final container = await show(tester);
      await tapLabel(tester, 'Quick capture');
      await tapText(tester, 'Lab tomorrow 15:00');
      await write(tester, 'Minutes', '90');
      await tapText(tester, 'Create event');
      final event = container.read(calEventsProvider).single;
      expect(event.title, 'Lab');
      expect(event.start.toLocal(), DateTime(2026, 12, 27, 15));
      expect(event.end.toLocal(), DateTime(2026, 12, 27, 16, 30));
    });

    testWidgets('a card asks for a topic, which can be new', (tester) async {
      final container = await sort(tester, 'Entropy :: Disorder');
      await tapText(tester, 'Create flashcard');
      expect(find.text('Name the new topic.'), findsOneWidget);
      expect(container.read(flashcardsProvider), isEmpty);
      await write(tester, 'New topic', 'Physics');
      await tapText(tester, 'Create flashcard');
      final card = container.read(flashcardsProvider).single;
      expect((card.front, card.back), ('Entropy', 'Disorder'));
      expect(
        container.read(topicsProvider).byId(card.topicId)?.name,
        'Physics',
      );
    });

    testWidgets('a study session goes to a topic that is there', (
      tester,
    ) async {
      final container = await show(tester);
      final topic = container
          .read(topicRepoProvider)
          .save(
            const Topic(id: '', name: 'Algebra'),
            message: 'Test',
          );
      await sort(tester, 'Matrices 45 min', kind: 'Study session');
      await tapText(tester, 'Log study session');
      expect(find.text('Choose a topic.'), findsOneWidget);
      await tapText(tester, 'Choose a topic');
      await tapText(tester, 'Algebra');
      await tapText(tester, 'Log study session');
      final session = containerOf(tester).read(studySessionsProvider).single;
      expect(session.topicId, topic.id);
      expect((session.minutes, session.notes), (45, 'Matrices'));
      expect(Day.of(session.at), Day(2026, 12, 26));
    });

    testWidgets('changing the kind keeps all words and what was corrected', (
      tester,
    ) async {
      final container = await sort(tester, 'Buy milk :: eggs');
      expect(written(tester, 'Back'), 'eggs');
      await tapText(tester, 'Task');
      expect(written(tester, 'Task'), 'Buy milk :: eggs');
      await write(tester, 'Task', 'Buy milk and eggs');
      await tapText(tester, 'Event');
      expect(written(tester, 'Event'), 'Buy milk and eggs');
      await tapText(tester, 'Create event');
      expect(find.textContaining('Write a start time'), findsOneWidget);
      await write(tester, 'Start', '9:30');
      await tapText(tester, 'Create event');
      final event = container.read(calEventsProvider).single;
      expect(event.title, 'Buy milk and eggs');
      expect(event.start.toLocal(), DateTime(2026, 12, 26, 9, 30));
    });

    testWidgets('diary and note texts are added to what is there', (
      tester,
    ) async {
      var container = await show(tester);
      final day = Day(2026, 12, 26);
      container
          .read(diaryEntryRepoProvider)
          .save(
            DiaryEntry(day: day, mood: 2, text: 'Morning.'),
            message: 'T',
          );
      container = await sort(tester, 'Evening.', kind: 'Diary');
      await tapText(tester, 'Add to diary');
      final entry = container.read(diaryEntriesProvider).single;
      expect(entry.text, 'Morning.\n\nEvening.');
      expect(entry.mood, 2);

      container
          .read(topicRepoProvider)
          .save(
            const Topic(id: '', name: 'Physics', notes: 'Old'),
            message: 'T',
          );
      container = await sort(tester, 'New idea', kind: 'Note');
      await tapText(tester, 'Choose a topic');
      await tapText(tester, 'Physics');
      await tapText(tester, 'Add to topic');
      expect(container.read(topicsProvider).single.notes, 'Old\n\nNew idea');
    });

    testWidgets('an item can be deleted after a question', (tester) async {
      final container = await sort(tester, 'Nothing');
      await tapText(tester, 'Delete');
      await tapText(tester, 'Cancel');
      expect(container.read(inboxItemsProvider), hasLength(1));
      await tapText(tester, 'Delete');
      await tapText(tester, 'Delete');
      expect(container.read(inboxItemsProvider), isEmpty);
      expect(find.text('Sort this item'), findsNothing);
    });

    for (final size in [phone, desktop]) {
      testWidgets('every kind fits at ${size.width} with large text', (
        tester,
      ) async {
        final container = await show(tester, size: size, textScale: 1.6);
        final item = container
            .read(inboxItemRepoProvider)
            .save(
              InboxItem(id: '', text: 'Long words ' * 40),
              message: 'T',
            );
        final shell = tester.element(find.byType(Shell));
        openSortDialog(shell, item);
        await tester.pumpAndSettle();
        for (final (_, name) in captureKinds) {
          await tapText(tester, name);
          expect(tester.takeException(), isNull, reason: name);
        }
      });
    }
  });

  test('the capture time comes from the id', () {
    expect(
      capturedAt(
        const InboxItem(id: '019b5a00-0000-7000-8000-000000000000', text: ''),
      ),
      DateTime.fromMillisecondsSinceEpoch(0x019b5a000000, isUtc: true),
    );
    expect(capturedAt(const InboxItem(id: 'other', text: '')), isNull);
  });
}
