import 'package:borrd/core/clock.dart';
import 'package:borrd/shell/lock.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/tabs_bar.dart';
import 'package:borrd/shell/undo.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/lock.dart';
import '../helpers/pump.dart';
import '../helpers/shell.dart';
import 'shell_helpers.dart';

void main() {
  late List<String> undone;

  setUp(() => undone = []);

  final modules = modulesProvider.overrideWithValue(testModules);

  Future<void> show(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
  }) => pumpAt(
    tester,
    const Shell(),
    size: size,
    textScale: textScale,
    overrides: [modules],
  );

  BuildContext page(WidgetTester tester) =>
      tester.element(find.byType(PageHost));

  Future<void> offer(
    WidgetTester tester, [
    String text = 'Deleted "Essay".',
    VoidCallback? onUndo,
  ]) async {
    showUndo(page(tester), text, onUndo ?? () => undone.add(text));
    await tester.pump();
  }

  final undo = find.widgetWithText(Btn, 'Undo');
  final bar = find.byKey(const Key('undo'));

  Future<void> open(WidgetTester tester, String id, {Object? args}) async {
    goTo(page(tester), id, args: args);
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [
    ('phone', phone),
    ('tablet', tablet),
    ('desktop', desktop),
  ]) {
    testWidgets('floats above the tabs and the capture button on a $name', (
      tester,
    ) async {
      await show(tester, size: size);
      await tester.pumpAndSettle();
      final content = tester.getRect(find.text('Good morning'));
      await offer(tester);
      final rect = tester.getRect(bar);
      final capture = tester.getRect(find.bySemanticsLabel('Quick capture'));
      expect(rect.bottom, lessThanOrEqualTo(capture.top));
      expect(rect.bottom, greaterThan(capture.top - 30));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(size.width));
      if (find.byType(TabsBar).evaluate().isNotEmpty) {
        expect(rect.bottom, lessThan(tester.getRect(find.byType(TabsBar)).top));
      }
      expect(tester.getRect(find.text('Good morning')), content);
    });
  }

  testWidgets('Undo undoes once and closes it', (tester) async {
    await show(tester);
    await offer(tester);
    // Both land before the next frame.
    await tester.tap(undo);
    await tester.tap(undo, warnIfMissed: false);
    await tester.pump();
    expect(undone, ['Deleted "Essay".']);
    expect(bar, findsNothing);
  });

  testWidgets('its close button only closes it', (tester) async {
    await show(tester);
    await offer(tester);
    await tapLabel(tester, 'Close the message');
    expect(bar, findsNothing);
    expect(undone, isEmpty);
  });

  testWidgets('hideUndo closes it for good, and needs none to be there', (
    tester,
  ) async {
    await show(tester, size: desktop);
    hideUndo(page(tester));
    await offer(tester);
    hideUndo(page(tester));
    await tester.pump();
    expect(bar, findsNothing);
    await pressWith(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyZ,
    );
    expect(undone, isEmpty);
    await offer(tester, 'Second');
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('a new one replaces the old one and has its full time', (
    tester,
  ) async {
    await show(tester);
    await offer(tester, 'First');
    await tester.pump(const Duration(seconds: 8));
    await offer(tester, 'Second');
    expect(find.text('First'), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Second'), findsOneWidget);
    await tester.tap(undo);
    await tester.pump();
    expect(undone, ['Second']);
  });

  testWidgets('one offered by Undo itself stays', (tester) async {
    await show(tester);
    await offer(
      tester,
      'First',
      () => showUndo(page(tester), 'Second', () => undone.add('Second')),
    );
    await tester.tap(undo);
    await tester.pump();
    expect(find.text('Second'), findsOneWidget);
  });

  group('time', () {
    testWidgets('it goes after about 10 seconds', (tester) async {
      await show(tester);
      await offer(tester);
      await tester.pump(const Duration(seconds: 9));
      expect(bar, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(bar, findsNothing);
      expect(undone, isEmpty);
    });

    testWidgets('it stays while the pointer is over it', (tester) async {
      await show(tester, size: desktop);
      await offer(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(bar));
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(bar, findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(bar, findsNothing);
    });

    testWidgets('it stays while it has focus', (tester) async {
      await show(tester, size: desktop);
      await offer(tester);
      final button = Focus.of(tester.element(find.text('Undo')));
      button.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(bar, findsOneWidget);
      button.unfocus();
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(bar, findsNothing);
    });

    testWidgets('it stays while a screen reader is on', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await show(tester);
      await offer(tester);
      await tester.pump(const Duration(minutes: 1));
      expect(bar, findsOneWidget);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(bar, findsNothing);
    });
  });

  testWidgets('is announced once, apart from its buttons', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    await offer(tester);
    expect(
      tester.getSemantics(find.text('Deleted "Essay".')),
      matchesSemantics(label: 'Deleted "Essay".', isLiveRegion: true),
    );
    handle.dispose();
  });

  group('the keyboard', () {
    for (final key in [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      testWidgets('${key.keyLabel} and Z undoes, once', (tester) async {
        await show(tester, size: desktop);
        await offer(tester);
        await pressWith(tester, key, LogicalKeyboardKey.keyZ);
        await pressWith(tester, key, LogicalKeyboardKey.keyZ);
        expect(undone, hasLength(1));
        expect(bar, findsNothing);
      });
    }

    testWidgets('Z alone and redo do nothing', (tester) async {
      await show(tester, size: desktop);
      await offer(tester);
      await press(tester, LogicalKeyboardKey.keyZ);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyZ,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(undone, isEmpty);
    });

    testWidgets('belongs to a text field with focus', (tester) async {
      await show(tester, size: desktop);
      await open(tester, 'calendar');
      await offer(tester);
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyZ,
      );
      expect(undone, isEmpty);
      expect(bar, findsOneWidget);
    });

    testWidgets('does nothing while the app is covered', (tester) async {
      final covered = ValueNotifier(false);
      addTearDown(covered.dispose);
      await pumpAt(
        tester,
        ValueListenableBuilder(
          valueListenable: covered,
          child: const Shell(),
          builder: (_, covered, child) =>
              TickerMode(enabled: !covered, child: child!),
        ),
        size: desktop,
        overrides: [modules],
      );
      await offer(tester);
      covered.value = true;
      await tester.pump();
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyZ,
      );
      expect(undone, isEmpty);
    });
  });

  group('another page', () {
    testWidgets('closes it for good', (tester) async {
      await show(tester, size: desktop);
      await offer(tester);
      await open(tester, 'cards');
      expect(bar, findsNothing);
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyZ,
      );
      await open(tester, 'today');
      expect(bar, findsNothing);
      expect(undone, isEmpty);
    });

    testWidgets('can have its own right after it opens', (tester) async {
      await show(tester);
      goTo(page(tester), 'cards');
      showUndo(page(tester), 'Moved', () {});
      await tester.pumpAndSettle();
      expect(find.text('Cards page'), findsOneWidget);
      expect(find.text('Moved'), findsOneWidget);
    });

    testWidgets('that replaces a page which got hidden closes it too', (
      tester,
    ) async {
      await show(tester);
      await open(tester, 'diary');
      await offer(tester);
      expect(bar, findsOneWidget);
      containerOf(tester).read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      containerOf(tester).read(privateHiddenProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
    });
  });

  testWidgets('goes when the diary is locked, though the page stays', (
    tester,
  ) async {
    await pumpAt(
      tester,
      const Shell(),
      size: desktop,
      overrides: [
        modules,
        lockedPages,
        ...FakeSystem(FakeClock(testTime)).overrides(),
      ],
    );
    await open(tester, 'diary');
    await offer(tester, 'Deleted "Dear diary".');
    final hidden = containerOf(tester).read(privateHiddenProvider.notifier);
    hidden.set(true);
    await tester.pump();
    expect(find.text('Your diary is locked'), findsOneWidget);
    expect(bar, findsNothing);
    await pressWith(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyZ,
    );
    expect(undone, isEmpty);
    hidden.set(false);
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
  });

  testWidgets('waits below a dialog until that is closed', (tester) async {
    await show(tester);
    showBorrdDialog<void>(
      page(tester),
      title: 'Edit',
      builder: (context) => Btn(
        'Delete',
        onPressed: () => showUndo(context, 'Deleted', () => undone.add('x')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await pressWith(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyZ,
    );
    expect(undone, isEmpty);
    await tester.pump(const Duration(minutes: 1));
    await tester.tap(find.widgetWithText(Btn, 'Close'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    await tester.tap(undo);
    await tester.pump();
    expect(undone, ['x']);
  });

  testWidgets('shows why undoing failed, and can try again', (tester) async {
    var works = false;
    await show(tester);
    await offer(tester, 'Deleted', () {
      if (!works) throw const FormatException('The disk is full');
      undone.add('x');
    });
    await tester.pump(const Duration(seconds: 8));
    await tester.tap(undo);
    await tester.pump();
    expect(find.textContaining('The disk is full'), findsOneWidget);
    expect(find.textContaining('could not be undone'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    works = true;
    await tester.tap(undo);
    await tester.pump();
    expect(undone, ['x']);
    expect(bar, findsNothing);
  });

  testWidgets('shows on a page without the shell, as in tests', (tester) async {
    await pumpAt(tester, appPage('cards'), overrides: [modules]);
    await offer(tester);
    expect(bar, findsOneWidget);
  });

  testWidgets('a very long text fits at every size', (tester) async {
    for (final size in [const Size(320, 568), const Size(844, 390), desktop]) {
      for (final scale in [1.0, 2.0]) {
        await show(tester, size: size, textScale: scale);
        await offer(tester, 'Deleted "${'A rather long name ' * 30}".');
        expect(tester.takeException(), isNull);
        final top = tester.getRect(find.byType(PageHost)).top;
        expect(tester.getRect(bar).top, greaterThanOrEqualTo(top));
        await tester.tap(undo);
        await tester.pump();
        expect(bar, findsNothing);
      }
    }
    expect(undone, hasLength(6));
  });
}
