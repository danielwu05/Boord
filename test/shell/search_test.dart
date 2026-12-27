import 'dart:async';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/calendar/event_editor.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

class _Broken extends FeatureModule {
  const _Broken();

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Broken', query))
      SearchHit.run(
        kind: SearchHit.actions,
        title: 'Broken',
        onOpen: (_) => throw StateError('broken'),
      ),
  ];
}

void main() {
  late Store store;
  final field = find.byType(EditableText);

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
  });

  Future<void> show(
    WidgetTester tester, [
    List<FeatureModule> modules = testModules,
  ]) async {
    await pumpAt(
      tester,
      const Shell(),
      size: desktop,
      store: store,
      overrides: [modulesProvider.overrideWithValue(modules)],
    );
    await tester.pumpAndSettle();
  }

  Future<void> shortcut(WidgetTester tester, [bool command = false]) =>
      pressWith(
        tester,
        command ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
      );

  testWidgets('the shortcuts do nothing above an event that is being edited', (
    tester,
  ) async {
    await show(tester, registry);
    final context = tester.element(find.byType(Shell));
    goTo(context, 'calendar');
    await tester.pumpAndSettle();
    editEvent(context, newEvent(testTime));
    await tester.pumpAndSettle();
    await tester.enterText(field.first, 'Half an event');
    await tester.pumpAndSettle();
    for (final command in [false, true]) {
      await shortcut(tester, command);
      expect(find.text('Open with'), findsNothing);
      expect(find.text('Half an event'), findsOneWidget);
    }
    // The same above the question about the changes.
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Keep your changes?'), findsOneWidget);
    await shortcut(tester);
    expect(find.text('Open with'), findsNothing);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Half an event'), findsOneWidget);
  });

  testWidgets('a diary note in the inbox follows the setting for previews', (
    tester,
  ) async {
    await show(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Shell)),
    );
    container
        .read(inboxItemRepoProvider)
        .save(
          const InboxItem(
            id: '',
            text: 'Precious thoughts',
            kind: CaptureKind.diary,
          ),
          message: 'Test',
        );
    await shortcut(tester);
    await tester.enterText(field.first, 'Precious');
    await tester.pumpAndSettle();
    expect(find.text('Diary note in the inbox'), findsOneWidget);
    expect(find.textContaining('thoughts', findRichText: true), findsNothing);
    container
        .read(settingsRepoProvider)
        .save(const Settings().copyWith(diaryPreviews: true), message: 'Test');
    await tester.pumpAndSettle();
    expect(find.text('Diary note in the inbox'), findsNothing);
    expect(find.textContaining('thoughts', findRichText: true), findsOneWidget);
  });

  testWidgets('Enter without results keeps the focus in the field', (
    tester,
  ) async {
    await show(tester);
    await shortcut(tester);
    await tester.enterText(field, 'zzz');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches “zzz”.'), findsOneWidget);
    expect(
      tester.state<EditableTextState>(field).widget.focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('Enter opens what was typed last', (tester) async {
    await show(tester);
    await shortcut(tester);
    await tester.enterText(field, 'hist');
    await tester.pumpAndSettle();
    // Without a frame in between.
    await tester.enterText(field, 'habits');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Habits page'), findsOneWidget);
  });

  testWidgets('search opens again after a result that failed', (tester) async {
    await show(tester, const [...testModules, _Broken()]);
    final errors = <Object>[];
    // The error of what the shortcut started ends up in its zone.
    await runZonedGuarded(
      () => shortcut(tester),
      (error, _) => errors.add(error),
    );
    await tester.enterText(field, 'broken');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(errors.single, isA<StateError>());
    await shortcut(tester);
    expect(find.text('Open with'), findsOneWidget);
  });
}
