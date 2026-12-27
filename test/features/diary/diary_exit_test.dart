import 'dart:ui' show AppExitResponse;

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_drafts.dart';
import 'package:borrd/features/diary/diary_today.dart';
import 'package:borrd/shell/lock.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/lock.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

/// Closing the window while diary text cannot be saved, in the whole app.
void main() {
  late FakeClock clock;
  late FailingStore store;
  late LockController lock;

  setUp(() {
    clock = FakeClock(testTime);
    store = FailingStore(Store.memory(clock: clock));
    addTearDown(store.close);
  });

  Future<void> open(WidgetTester tester, String page) async {
    await loadFonts(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    final system = FakeSystem(clock);
    lock = system.newLock();
    await lock.setPin('1234');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          lockedPages,
          ...system.overrides(lock: lock),
        ],
        child: const BorrdApp(),
      ),
    );
    await tester.pumpAndSettle();
    goTo(tester.element(find.byType(PageHost)), page);
    await tester.pumpAndSettle();
  }

  Future<AppExitResponse> exit(WidgetTester tester) async {
    final response = await tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    return response;
  }

  final message = find.text(
    'Some diary text could not be saved. Closing again loses it.',
  );

  testWidgets('a refused close is explained on another page', (tester) async {
    await open(tester, 'diary');
    store.failing = true;
    await tester.enterText(entryField.first, 'Precious');
    goTo(tester.element(find.byType(PageHost)), 'life');
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    expect(await exit(tester), AppExitResponse.cancel);
    expect(message, findsOneWidget);
    expect(find.textContaining('Precious'), findsNothing);
    // It is no longer true once the text is saved.
    store.failing = false;
    await tester.pump(DiaryDrafts.retryAfter);
    await tester.pumpAndSettle();
    expect(message, findsNothing);
  });

  testWidgets('also while the app is locked, and it can be closed', (
    tester,
  ) async {
    await open(tester, 'diary');
    store.failing = true;
    await tester.enterText(entryField.first, 'Precious');
    lock.lockNow();
    await tester.pumpAndSettle();
    expect(find.text('borrd is locked'), findsOneWidget);
    expect(await exit(tester), AppExitResponse.cancel);
    expect(message.hitTestable(), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close the message'));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    expect(await exit(tester), AppExitResponse.exit);
  });

  testWidgets('also for a quick note', (tester) async {
    await open(tester, 'today');
    final field = find.descendant(
      of: find.byType(NoteBlock),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(field);
    store.failing = true;
    await tester.enterText(field, 'Precious');
    expect(await exit(tester), AppExitResponse.cancel);
    expect(message.hitTestable(), findsOneWidget);
    store.failing = false;
    await tester.enterText(field, 'Precious 2');
    await tester.pump(DiaryDrafts.keepAfter);
    await tester.pumpAndSettle();
    expect(message, findsNothing);
  });
}
