import 'dart:convert';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/backup.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/settings/data_section.dart';
import 'package:borrd/platform/files.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/lock.dart';
import '../../helpers/pump.dart';

void main() {
  late FakeClock clock;
  late FakeSystem system;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    system = FakeSystem(clock);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
  });

  Future<ProviderContainer> show(WidgetTester tester) async {
    await pumpAt(
      tester,
      const SingleChildScrollView(child: DataSection()),
      store: store,
      clock: clock,
      overrides: system.overrides(),
    );
    return ProviderScope.containerOf(tester.element(find.byType(DataSection)));
  }

  /// Waits for work in isolates until [text] is on screen.
  Future<void> waitFor(WidgetTester tester, String text) async {
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (find.textContaining(text).evaluate().isNotEmpty) return;
    }
    fail('No "$text"');
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pump();
  }

  void addTask(Store store, String title) => store.commit('Added a task', [
    Change.set('task', title, {'title': title}),
  ]);

  Future<Uint8List> backupOf(WidgetTester tester, Store store) async =>
      (await tester.runAsync(() => exportBackup(store)))!;

  testWidgets('a backup is saved, and restores elsewhere', (tester) async {
    addTask(store, 'Read');
    await show(tester);
    expect(find.textContaining('not encrypted'), findsOneWidget);
    await tap(tester, 'Back up everything');
    await waitFor(tester, 'Backup saved');
    expect(find.text('Making the backup'), findsNothing);
    final MapEntry(key: name, value: bytes) = system.files.saved.entries.single;
    expect(name, 'borrd backup 2026-12-26.borrd');

    store = Store.memory(clock: clock);
    addTearDown(store.close);
    addTask(store, 'Mine');
    system.files.nextPick = PickedFile(name, bytes);
    final container = await show(tester);
    container.listen(tasksProvider, (_, _) {});
    expect(container.read(tasksProvider), hasLength(1));
    await tap(tester, 'Restore a backup');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing here is deleted'), findsOneWidget);
    await tap(tester, 'Restore');
    await waitFor(tester, 'Backup restored: 1 change added.');
    expect(container.read(tasksProvider).map((t) => t.title), ['Mine', 'Read']);
    // Lists still follow writes afterwards.
    container
        .read(taskRepoProvider)
        .save(
          const Task(id: '', title: 'New'),
          message: 'Added',
        );
    expect(container.read(tasksProvider), hasLength(3));

    await tap(tester, 'Restore a backup');
    await tester.pumpAndSettle();
    await tap(tester, 'Restore');
    await waitFor(tester, 'already here');
  });

  testWidgets('a bad file is refused with the reason', (tester) async {
    addTask(store, 'Read');
    final bytes = await backupOf(tester, store);
    await show(tester);
    for (final (content, reason) in [
      (utf8.encode('cards'), 'not a borrd backup'),
      (bytes.sublist(0, bytes.length - 40), 'cut short'),
      (Uint8List.fromList(bytes)..[80] ^= 1, 'damaged or was edited'),
    ]) {
      system.files.nextPick = PickedFile('file', content);
      await tap(tester, 'Restore a backup');
      await tester.pumpAndSettle();
      await tap(tester, 'Restore');
      await waitFor(tester, reason);
    }
  });

  testWidgets('cancelling changes and claims nothing', (tester) async {
    addTask(store, 'Read');
    final bytes = await backupOf(tester, store);
    await show(tester);
    system.files.cancels = true;
    await tap(tester, 'Back up everything');
    await waitFor(tester, 'No backup was saved.');
    await tap(tester, 'Restore a backup');
    await tester.pumpAndSettle();
    expect(find.text('Restore this backup?'), findsNothing);
    system.files
      ..cancels = false
      ..nextPick = PickedFile('b', bytes);
    await tap(tester, 'Restore a backup');
    await tester.pumpAndSettle();
    await tap(tester, 'Cancel');
    await tester.pumpAndSettle();
    expect(find.textContaining('restored'), findsNothing);
  });

  testWidgets('Markdown is saved as a zip file', (tester) async {
    await show(tester);
    await tap(tester, 'Export everything as Markdown');
    await waitFor(tester, 'nothing to export');
    addTask(store, 'Read');
    await tap(tester, 'Export everything as Markdown');
    await waitFor(tester, 'Export saved');
    final file = system.files.saved['borrd Markdown 2026-12-26.zip']!;
    expect(latin1.decode(file), allOf(startsWith('PK'), contains('Read')));
  });

  testWidgets('a locked diary is not exported without the PIN', (tester) async {
    await system.setPin('1234', scope: LockScope.diary);
    addTask(store, 'Read');
    await show(tester);
    for (final (button, done) in [
      ('Back up everything', 'Backup saved'),
      ('Export everything as Markdown', 'Export saved'),
    ]) {
      system.files.saved.clear();
      final container = await show(tester);
      await tap(tester, button);
      await tester.pumpAndSettle();
      expect(find.text('Unlock the diary first'), findsOneWidget);
      await tap(tester, 'Close');
      await tester.pumpAndSettle();
      expect(system.files.saved, isEmpty);
      await tap(tester, button);
      await tester.pumpAndSettle();
      for (final digit in ['1', '2', '3', '4']) {
        await tap(tester, digit);
      }
      await waitFor(tester, done);
      expect(system.files.saved, hasLength(1));
      container.read(tasksProvider);
    }
  });

  testWidgets('what went wrong while saving is shown', (tester) async {
    addTask(store, 'Read');
    await pumpAt(
      tester,
      const SingleChildScrollView(child: DataSection()),
      store: store,
      clock: clock,
      overrides: (system..files.fails = true).overrides(),
    );
    await tap(tester, 'Back up everything');
    await waitFor(tester, 'The file could not be saved.');
    expect(find.widgetWithText(Btn, 'Back up everything'), findsOneWidget);
  });

  testWidgets('fits everywhere', (tester) async {
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: DataSection()),
    );
  });
}
