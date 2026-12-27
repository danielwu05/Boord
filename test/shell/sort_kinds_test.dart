import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/sort_dialog.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

/// Changing the kind of a captured item never drops a part of it.
void main() {
  late Store store;

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
  });

  Future<ProviderContainer> sort(
    WidgetTester tester,
    String text,
    CaptureKind kind,
  ) async {
    await pumpAt(
      tester,
      const Shell(),
      size: desktop,
      store: store,
      clock: FakeClock(testTime),
      overrides: [modulesProvider.overrideWithValue(testModules)],
    );
    final container = containerOf(tester);
    final item = container
        .read(inboxItemRepoProvider)
        .save(
          InboxItem(id: '', text: text, kind: kind),
          message: 'Test',
        );
    openSortDialog(tester.element(find.byType(Shell)), item);
    await tester.pumpAndSettle();
    return container;
  }

  Finder field(String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(Field)).first,
    matching: find.byType(EditableText),
  );

  Future<void> write(WidgetTester tester, String label, String text) async {
    await tester.enterText(field(label), text);
    await tester.pumpAndSettle();
  }

  String written(WidgetTester tester, String label) =>
      tester.widget<EditableText>(field(label)).controller.text;

  Future<void> press(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a note on its way to the diary is hidden with the diary', (
    tester,
  ) async {
    final container = await sort(tester, 'A plain note', CaptureKind.note);
    await press(tester, 'Diary');
    await tester.enterText(find.byType(EditableText).first, 'Dear diary');
    await tester.pumpAndSettle();
    container.read(privateHiddenProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect(find.textContaining('Dear diary'), findsNothing);
    expect(find.textContaining('once the diary is unlocked'), findsOneWidget);
    container.read(privateHiddenProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(find.text('Dear diary'), findsOneWidget);
  });

  testWidgets('the back of a card stays when its front was corrected', (
    tester,
  ) async {
    final container = await sort(
      tester,
      'Entropy :: Disorder',
      CaptureKind.card,
    );
    await write(tester, 'Front', 'Entropy (S)');
    await press(tester, 'Note');
    expect(written(tester, 'Note'), 'Entropy (S) :: Disorder');
    await write(tester, 'New topic', 'Physics');
    await press(tester, 'Add to topic');
    expect(
      container.read(topicsProvider).single.notes,
      'Entropy (S) :: Disorder',
    );
  });

  testWidgets('the time of an event stays when its title was corrected', (
    tester,
  ) async {
    final container = await sort(
      tester,
      'Lab tomorrow 15:00',
      CaptureKind.event,
    );
    await write(tester, 'Event', 'Lab 3');
    await press(tester, 'Task');
    expect(written(tester, 'Task'), 'Lab 3, 15:00');
    await press(tester, 'Create task');
    final task = container.read(tasksProvider).single;
    expect((task.title, task.due), ('Lab 3, 15:00', Day(2026, 12, 27)));
  });

  testWidgets('a corrected back or time stays too', (tester) async {
    await sort(tester, 'Entropy :: Disorder', CaptureKind.card);
    await write(tester, 'Back', 'Chaos');
    await press(tester, 'Task');
    expect(written(tester, 'Task'), 'Entropy :: Chaos');

    await sort(tester, 'Lab tomorrow 15:00', CaptureKind.event);
    await write(tester, 'Start', '16:30');
    await write(tester, 'Minutes', '90');
    await press(tester, 'Note');
    expect(written(tester, 'Note'), 'Lab, 27/12/2026, 16:30, 90 min');
  });

  testWidgets('switching back and forth repeats nothing', (tester) async {
    await sort(tester, 'Entropy :: Disorder', CaptureKind.card);
    await write(tester, 'Front', 'Entropy (S)');
    for (var i = 0; i < 2; i++) {
      await press(tester, 'Note');
      expect(written(tester, 'Note'), 'Entropy (S) :: Disorder');
      await press(tester, 'Task');
      expect(written(tester, 'Task'), 'Entropy (S) :: Disorder');
      await press(tester, 'Flashcard');
      expect(written(tester, 'Front'), 'Entropy (S)');
      expect(written(tester, 'Back'), 'Disorder');
    }

    final container = await sort(
      tester,
      'Lab tomorrow 15:00',
      CaptureKind.event,
    );
    await write(tester, 'Event', 'Lab 3');
    for (var i = 0; i < 2; i++) {
      await press(tester, 'Task');
      expect(written(tester, 'Task'), 'Lab 3, 15:00');
      await press(tester, 'Note');
      expect(written(tester, 'Note'), 'Lab 3, 27/12/2026, 15:00');
      await press(tester, 'Event');
      expect(written(tester, 'Event'), 'Lab 3');
      expect(written(tester, 'Start'), '15:00');
    }
    await press(tester, 'Create event');
    final event = container.read(calEventsProvider).single;
    expect(event.title, 'Lab 3');
    expect(event.start.toLocal(), DateTime(2026, 12, 27, 15));
  });

  testWidgets('a part that was changed inside the title is not repeated', (
    tester,
  ) async {
    await sort(tester, 'Entropy :: Disorder', CaptureKind.card);
    await write(tester, 'Front', 'Entropy (S)');
    await press(tester, 'Note');
    await write(tester, 'Note', 'Entropy (S) :: Chaos');
    await press(tester, 'Flashcard');
    expect(written(tester, 'Front'), 'Entropy (S)');
    expect(written(tester, 'Back'), 'Chaos');

    await sort(tester, 'Lab tomorrow 15:00', CaptureKind.event);
    await write(tester, 'Event', 'Lab 3');
    await press(tester, 'Task');
    await write(tester, 'Task', 'Lab 3, 16:00, bring paper');
    await press(tester, 'Event');
    expect(written(tester, 'Event'), 'Lab 3, 16:00, bring paper');
    await press(tester, 'Task');
    expect(written(tester, 'Task'), 'Lab 3, 16:00, bring paper');
  });

  for (final (kind, button) in [
    ('Event', 'Create event'),
    ('Task', 'Create task'),
  ]) {
    testWidgets('words added to a note keep the day of the $kind', (
      tester,
    ) async {
      final container = await sort(
        tester,
        'Lab tomorrow 15:00',
        CaptureKind.event,
      );
      await write(tester, 'Event', 'Lab 3');
      await press(tester, 'Note');
      await write(tester, 'Note', 'Lab 3, 27/12/2026, 15:00, bring paper');
      await press(tester, kind);
      await press(tester, button);
      if (kind == 'Task') {
        final task = container.read(tasksProvider).single;
        expect(task.title, 'Lab 3, bring paper, 15:00');
        expect(task.due, Day(2026, 12, 27));
      } else {
        final event = container.read(calEventsProvider).single;
        expect(event.title, 'Lab 3, bring paper');
        expect(event.start.toLocal(), DateTime(2026, 12, 27, 15));
      }
    });
  }

  testWidgets('a date that was changed inside the note counts', (tester) async {
    final container = await sort(
      tester,
      'Lab tomorrow 15:00',
      CaptureKind.event,
    );
    await write(tester, 'Event', 'Lab 3');
    await press(tester, 'Note');
    await write(tester, 'Note', 'Lab 3, 29/12/2026, 15:00');
    await press(tester, 'Event');
    await press(tester, 'Create event');
    final event = container.read(calEventsProvider).single;
    expect(event.title, 'Lab 3');
    expect(event.start.toLocal(), DateTime(2026, 12, 29, 15));
  });

  testWidgets('a date in a sentence only leaves it for a day field', (
    tester,
  ) async {
    await sort(tester, 'The Bastille', CaptureKind.note);
    const text = 'The Bastille 14/07/1789 and its causes';
    await write(tester, 'Note', text);
    await press(tester, 'Flashcard');
    expect(written(tester, 'Front'), text);
    await press(tester, 'Event');
    expect(written(tester, 'Event'), 'The Bastille and its causes');
  });

  testWidgets('a time that became a range is not cut in half', (tester) async {
    await sort(tester, 'Lab tomorrow 15:00', CaptureKind.event);
    await write(tester, 'Event', 'Lab 3');
    await press(tester, 'Note');
    await write(tester, 'Note', 'Lab 3, 27/12/2026, 15:00 - 16:30');
    await press(tester, 'Event');
    expect(written(tester, 'Event'), 'Lab 3, 15:00 - 16:30');
  });

  testWidgets('words written into a note are read for another kind', (
    tester,
  ) async {
    await sort(tester, 'Lab', CaptureKind.note);
    await write(tester, 'Note', 'Lab 3 tomorrow 15:00');
    await press(tester, 'Event');
    expect(written(tester, 'Event'), 'Lab 3');
    expect(written(tester, 'Start'), '15:00');
  });

  testWidgets('a value nobody gave is not added', (tester) async {
    await sort(tester, 'Read', CaptureKind.task);
    await write(tester, 'Task', 'Read more');
    await press(tester, 'Event');
    expect(written(tester, 'Minutes'), '60');
    await press(tester, 'Note');
    expect(written(tester, 'Note'), 'Read more');
  });

  testWidgets('without corrections all words stay as they were captured', (
    tester,
  ) async {
    await sort(tester, 'Lab tomorrow 15:00', CaptureKind.event);
    await press(tester, 'Task');
    expect(written(tester, 'Task'), 'Lab, 15:00');
    await press(tester, 'Note');
    expect(written(tester, 'Note'), 'Lab tomorrow 15:00');
    await press(tester, 'Event');
    expect(written(tester, 'Event'), 'Lab');
  });

  testWidgets('a failed delete says so and keeps the item', (tester) async {
    await sort(tester, 'Precious', CaptureKind.task);
    store.close();
    await press(tester, 'Delete');
    await press(tester, 'Delete');
    expect(tester.takeException(), isNull);
    expect(find.text('Sort this item'), findsOneWidget);
    expect(find.textContaining('could not be deleted'), findsOneWidget);
  });
}
