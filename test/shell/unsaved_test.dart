import 'dart:ui' show AppExitResponse;

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/calendar/event_editor.dart';
import 'package:borrd/features/cards/card_editor.dart';
import 'package:borrd/features/gym/session_dialog.dart' as gym;
import 'package:borrd/features/habits/habit_dialog.dart';
import 'package:borrd/features/planner/task_dialog.dart';
import 'package:borrd/features/topics/topic_dialogs.dart';
import 'package:borrd/shell/app_message.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/sort_dialog.dart';
import 'package:borrd/shell/unsaved.dart';
import 'package:borrd/ui/ui.dart' show TextInput;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/diary/helpers.dart' show FailingStore;
import '../helpers/lock.dart';
import '../helpers/pump.dart';

/// Closing the window while something typed is not saved, in the whole app.
void main() {
  late FakeClock clock;
  late FailingStore store;

  setUp(() {
    clock = FakeClock(testTime);
    store = FailingStore(Store.memory(clock: clock));
    addTearDown(store.close);
  });

  Future<BuildContext> open(WidgetTester tester) async {
    await loadFonts(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = desktop;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          ...FakeSystem(clock).overrides(),
        ],
        child: const BorrdApp(),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(PageHost));
  }

  Future<AppExitResponse> exit(WidgetTester tester) async {
    final response = await tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    return response;
  }

  final message = find.text(Unsaved.message);
  final inDialog = find.descendant(
    of: find.byKey(const Key('dialog')),
    matching: find.byType(EditableText),
  );

  final editors = <String, void Function(BuildContext)>{
    'a task': (context) => editTask(context, const Task(id: '', title: '')),
    'a habit': openHabitDialog,
    'a topic': openTopicDialog,
    'an event': (context) => editEvent(
      context,
      CalEvent(
        id: '',
        title: '',
        start: testTime,
        end: testTime.add(const Duration(hours: 1)),
      ),
    ),
    'a gym session': gym.showSessionDialog,
    'an inbox item': (context) => openSortDialog(
      context,
      ProviderScope.containerOf(context)
          .read(inboxItemRepoProvider)
          .save(
            const InboxItem(id: '', text: 'Buy milk'),
            message: 'Test',
          ),
    ),
  };
  editors.forEach((name, show) {
    testWidgets('refuses to close once while $name is being typed', (
      tester,
    ) async {
      final context = await open(tester);
      show(context);
      await tester.pumpAndSettle();
      expect(await exit(tester), AppExitResponse.exit);
      await tester.enterText(inDialog.first, 'Precious');
      await tester.pump();
      expect(await exit(tester), AppExitResponse.cancel);
      expect(message, findsOneWidget);
      expect(find.text('Precious'), findsWidgets);
      expect(await exit(tester), AppExitResponse.exit);
    });
  });

  testWidgets('the message goes once it is saved, and counts anew', (
    tester,
  ) async {
    final context = await open(tester);
    for (var i = 0; i < 2; i++) {
      editTask(context, const Task(id: '', title: ''));
      await tester.pumpAndSettle();
      await tester.enterText(inDialog.first, 'Task $i');
      await tester.pump();
      expect(await exit(tester), AppExitResponse.cancel);
      expect(message, findsOneWidget);
      // Closing the message is no answer to it.
      await tester.tap(find.bySemanticsLabel('Close the message'));
      await tester.pumpAndSettle();
      expect(await exit(tester), AppExitResponse.cancel);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(inDialog, findsNothing);
      expect(message, findsNothing);
      expect(await exit(tester), AppExitResponse.exit);
    }
  });

  testWidgets('another message does not count as its answer', (tester) async {
    final context = await open(tester);
    editTask(context, const Task(id: '', title: ''));
    await tester.pumpAndSettle();
    await tester.enterText(inDialog.first, 'Precious');
    expect(await exit(tester), AppExitResponse.cancel);
    final messages = ProviderScope.containerOf(
      context,
    ).read(appMessageProvider.notifier)..close();
    messages.show('other', 'Something else');
    await tester.pumpAndSettle();
    expect(await exit(tester), AppExitResponse.cancel);
    expect(message, findsOneWidget);
  });

  testWidgets('the name in the settings is saved, or refuses', (tester) async {
    final context = await open(tester);
    final container = ProviderScope.containerOf(context);
    goTo(context, 'settings');
    await tester.pumpAndSettle();
    final name = find.byWidgetPredicate(
      (w) => w is TextInput && w.hint == 'For the greeting on Today',
    );
    await tester.ensureVisible(name);
    store.failing = true;
    await tester.enterText(name, 'Ana');
    expect(await exit(tester), AppExitResponse.cancel);
    store.failing = false;
    expect(await exit(tester), AppExitResponse.exit);
    expect(container.read(settingsProvider).userName, 'Ana');
  });

  testWidgets('a new study session that is typed counts too', (tester) async {
    final context = await open(tester);
    goTo(context, 'log');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Physics');
    await tester.pump();
    expect(await exit(tester), AppExitResponse.cancel);
    expect(await exit(tester), AppExitResponse.exit);
  });

  testWidgets('a card is kept on the device, so only a failure refuses', (
    tester,
  ) async {
    final context = await open(tester);
    showCardEditor(context);
    await tester.pumpAndSettle();
    await tester.enterText(inDialog.first, 'Half a question');
    expect(await exit(tester), AppExitResponse.exit);
    expect(store.deviceValue('cards.drafts'), contains('Half a question'));
    store.failing = true;
    await tester.enterText(inDialog.first, 'Half a question more');
    expect(await exit(tester), AppExitResponse.cancel);
    expect(message, findsOneWidget);
    store.failing = false;
    expect(await exit(tester), AppExitResponse.exit);
  });

  testWidgets('topic notes are saved, so only a failure refuses', (
    tester,
  ) async {
    final context = await open(tester);
    final topics = ProviderScope.containerOf(context).read(topicRepoProvider);
    final topic = topics.save(
      const Topic(id: '', name: 'Physics'),
      message: 'Test',
    );
    goTo(context, 'topics', args: topic);
    await tester.pumpAndSettle();
    final notes = find.byWidgetPredicate(
      (w) => w is EditableText && w.maxLines != 1,
    );
    await tester.enterText(notes.first, 'Notes');
    expect(await exit(tester), AppExitResponse.exit);
    expect(topics.get(topic.id)!.notes, 'Notes');
    store.failing = true;
    await tester.enterText(notes.first, 'Notes and more');
    expect(await exit(tester), AppExitResponse.cancel);
    store.failing = false;
    expect(await exit(tester), AppExitResponse.exit);
    expect(topics.get(topic.id)!.notes, 'Notes and more');
  });
}
