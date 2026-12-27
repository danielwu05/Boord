import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/quick_capture.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/diary/helpers.dart' show FailingStore;
import '../helpers/pump.dart';
import 'shell_helpers.dart';

class _CountingStore extends FailingStore {
  _CountingStore(super.inner);

  int writes = 0;

  @override
  void setDeviceValue(String key, String? value) {
    super.setDeviceValue(key, value);
    writes++;
  }
}

void main() {
  late _CountingStore store;

  setUp(() {
    store = _CountingStore(Store.memory(clock: FakeClock(testTime)));
    addTearDown(store.close);
  });

  /// Starts the app with what is in [store].
  Future<ProviderContainer> start(
    WidgetTester tester, {
    bool locked = false,
  }) async {
    await pumpAt(
      tester,
      const Shell(),
      store: store,
      overrides: [modulesProvider.overrideWithValue(testModules)],
    );
    final container = containerOf(tester);
    if (locked) container.read(privateHiddenProvider.notifier).set(true);
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> open(WidgetTester tester) => tapLabel(tester, 'Quick capture');

  Future<void> choose(WidgetTester tester, String kind) async {
    await tester.tap(find.text(kind).last);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(EditableText), text);
    await tester.pump();
  }

  String shown(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  Future<void> pause(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 1));

  group('with Diary chosen', () {
    testWidgets('"a :: b" stays a diary text and is hidden with the diary', (
      tester,
    ) async {
      final container = await start(tester);
      await open(tester);
      await choose(tester, 'Diary');
      await type(tester, 'Mood :: awful, secret');
      await tester.pumpAndSettle();
      expect(find.textContaining('flashcard'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Saved as diary'), findsOneWidget);
      expect(container.read(inboxItemsProvider).single.kind, CaptureKind.diary);
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('secret'), findsNothing);
    });

    testWidgets('an unsaved "a :: b" is hidden when the diary locks', (
      tester,
    ) async {
      final container = await start(tester);
      await open(tester);
      await choose(tester, 'Diary');
      await type(tester, 'Mood :: awful, secret');
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('secret'), findsNothing);
      expect(container.read(inboxItemsProvider).single.kind, CaptureKind.diary);
    });
  });

  group('the draft', () {
    testWidgets('is there after a restart, with its kind', (tester) async {
      await start(tester);
      await open(tester);
      await choose(tester, 'Note');
      await type(tester, 'Half a thou');
      await pause(tester);
      final container = await start(tester);
      await open(tester);
      expect(shown(tester), 'Half a thou');
      expect(container.read(captureDraftProvider).kind, CaptureKind.note);
      await choose(tester, 'Save to inbox');
      await start(tester);
      await open(tester);
      expect(shown(tester), isEmpty);
    });

    testWidgets('is written once for quick typing, and at once on leaving', (
      tester,
    ) async {
      await start(tester);
      await open(tester);
      final before = store.writes;
      await type(tester, 'H');
      await type(tester, 'Ha');
      await type(tester, 'Half');
      expect(store.writes, before);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(store.writes, before + 1);
      await pause(tester);
      expect(store.writes, before + 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await start(tester);
      await open(tester);
      expect(shown(tester), 'Half');
    });

    testWidgets('survives a failed write and damaged data', (tester) async {
      await start(tester);
      await open(tester);
      store.failing = true;
      await type(tester, 'Precious');
      await pause(tester);
      expect(tester.takeException(), isNull);
      store.failing = false;
      await type(tester, 'Precious!');
      await pause(tester);
      await start(tester);
      await open(tester);
      expect(shown(tester), 'Precious!');
      for (final damaged in ['{', '[]', '{"text":1}', '{"kind":"task"}']) {
        store.setDeviceValue(CaptureDrafts.deviceKey, damaged);
        await start(tester);
        await open(tester);
        expect(shown(tester), isEmpty, reason: damaged);
      }
    });

    testWidgets('of the diary is not shown while it is locked, nor lost', (
      tester,
    ) async {
      await start(tester);
      await open(tester);
      await choose(tester, 'Diary');
      await type(tester, 'Very private');
      await pause(tester);

      final container = await start(tester, locked: true);
      await open(tester);
      expect(find.text('Very private'), findsNothing);
      expect(
        find.text('Diary items show here once the diary is unlocked.'),
        findsOneWidget,
      );
      container.read(privateHiddenProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(find.text('Very private'), findsOneWidget);
      expect(container.read(inboxItemsProvider), hasLength(1));
    });

    testWidgets('of the diary written while it is locked is not shown again', (
      tester,
    ) async {
      final container = await start(tester, locked: true);
      await open(tester);
      await choose(tester, 'Diary');
      await type(tester, 'Very private');
      await press(tester, LogicalKeyboardKey.escape);
      await open(tester);
      expect(find.text('Very private'), findsNothing);
      expect(shown(tester), isEmpty);
      expect(container.read(inboxItemsProvider).single.text, 'Very private');
    });

    testWidgets('of the diary is hidden and kept when the inbox fails', (
      tester,
    ) async {
      var container = await start(tester);
      await open(tester);
      await choose(tester, 'Diary');
      await type(tester, 'Very private');
      await pause(tester);
      store.failingCommits = true;
      container.read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Very private'), findsNothing);
      expect(shown(tester), isEmpty);
      // Another draft does not replace it.
      await choose(tester, 'Task');
      await type(tester, 'Buy milk');
      await pause(tester);

      container = await start(tester, locked: true);
      await open(tester);
      expect(shown(tester), 'Buy milk');
      store.failingCommits = false;
      container.read(privateHiddenProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(shown(tester), 'Buy milk');
      expect(container.read(inboxItemsProvider).single.text, 'Very private');
      expect(container.read(inboxItemsProvider).single.kind, CaptureKind.diary);
    });
  });

  testWidgets('a failed clearing says so and keeps the items', (tester) async {
    final container = await start(tester);
    container
        .read(inboxItemRepoProvider)
        .save(
          const InboxItem(id: '', text: 'One'),
          message: 'Test',
        );
    await open(tester);
    store.failing = true;
    await choose(tester, 'Clear');
    await choose(tester, 'Clear');
    expect(tester.takeException(), isNull);
    expect(find.textContaining('could not be cleared'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    store.failing = false;
    await choose(tester, 'Clear');
    await choose(tester, 'Clear');
    expect(find.textContaining('could not be cleared'), findsNothing);
    expect(container.read(inboxItemsProvider), isEmpty);
  });
}
