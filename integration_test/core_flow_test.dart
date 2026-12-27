import 'dart:io';

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/main.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/lock.dart';

/// One card from its creation to its return from the history, with a restart in
/// between, on a real device and with a real file. The keyring is a fake, so
/// that nothing of the user's is touched.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('what was made is still there after a restart', (tester) async {
    final folder = Directory.systemTemp.createTempSync('borrd_flow');
    addTearDown(() => folder.deleteSync(recursive: true));
    final clock = FakeClock(DateTime(2026, 12, 14, 10));

    ProviderContainer container() =>
        ProviderScope.containerOf(tester.element(find.byType(BorrdApp)));

    Future<void> start() async {
      final app = await tester.runAsync(
        () => openApp(
          support: () async => folder,
          clock: clock,
          overrides: FakeSystem(clock).overrides(),
        ),
      );
      await tester.pumpWidget(app!);
      await tester.pumpAndSettle();
      expect(find.byType(Shell), findsOneWidget);
    }

    Future<void> stop() async {
      final store = container().read(storeProvider);
      await tester.pumpWidget(const SizedBox());
      store.close();
    }

    Future<void> page(String id) async {
      goTo(tester.element(find.byType(PageHost)), id);
      await tester.pumpAndSettle();
    }

    Future<void> press(Finder what) async {
      await tester.ensureVisible(what.last);
      await tester.pumpAndSettle();
      await tester.tap(what.last);
      // Steps of a review ignore a second press for a moment.
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }

    Future<void> type(String label, String text) async {
      final field = find.descendant(
        of: find.byWidgetPredicate((w) => w is Field && w.label == label),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
    }

    await start();
    await page('cards');
    await press(find.text('Add card'));
    await type('Front', 'What is entropy?');
    await type('Back', 'Disorder');
    await type('Name of the new topic', 'Physics');
    await press(find.text('Save'));
    expect(find.text('Physics'), findsWidgets);

    await page('review');
    await press(find.text('Start cards'));
    expect(find.text('What is entropy?'), findsOneWidget);
    await press(find.text('Show answer'));
    await press(find.text('Easy'));
    final review = container().read(reviewsProvider).single;
    expect(review.grade, 4);

    await page('diary');
    await tester.enterText(find.byType(EditableText).first, 'A good day');
    // Leaving the page saves it.
    await page('calendar');
    await press(find.text('Month'));
    final state = container().read(reviewEngineProvider).stateOf(
      ItemKind.card,
      [review],
      clock.now(),
    )!;
    final due = Day.of(state.due);
    expect(due, isNot(Day.of(clock.now())));
    // Phones show a dot, so this reads what a screen reader says.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Pressable &&
            (w.label ?? '').contains(' ${due.date} December') &&
            w.label!.endsWith('1 review'),
      ),
      findsOneWidget,
    );

    await stop();
    await start();
    final diary = container().read(diaryEntriesProvider).single;
    expect(diary.text, 'A good day');
    expect(container().read(reviewsProvider).single.id, review.id);
    await page('diary');
    expect(find.text('A good day'), findsWidgets);

    final card = container().read(flashcardsProvider).single;
    goTo(tester.element(find.byType(PageHost)), 'cards', args: card);
    await tester.pumpAndSettle();
    await press(find.text('Delete card'));
    expect(container().read(flashcardsProvider), isEmpty);
    await page('history');
    await press(find.text('Deleted a card from "Physics"'));
    await press(find.text('Version before'));
    await press(find.text('Restore this version'));
    await press(find.text('Restore'));
    expect(container().read(flashcardsProvider).single, card);
    await stop();
  });
}
