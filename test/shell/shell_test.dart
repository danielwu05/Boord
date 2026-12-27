import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/sidebar.dart';
import 'package:borrd/shell/tabs_bar.dart';
import 'package:borrd/ui/ui.dart' show BorrdLogo;
import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/ui/ui.dart' show Wordmark, cap;
import 'package:flutter/material.dart' show TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

void main() {
  late Store store;

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = desktop,
    double textScale = 1,
  }) => pumpAt(
    tester,
    const Shell(),
    size: size,
    store: store,
    textScale: textScale,
    overrides: [modulesProvider.overrideWithValue(testModules)],
  );

  void saveSettings(WidgetTester tester, Settings Function(Settings) change) {
    final container = containerOf(tester);
    container
        .read(settingsRepoProvider)
        .save(change(container.read(settingsProvider)), message: 'Test');
  }

  testWidgets('the wordmark has its second r in the accent colour', (
    tester,
  ) async {
    await pumpAt(tester, const Center(child: Wordmark()));
    final text = tester.widget<Text>(find.text('borrd'));
    final accent = BorrdTheme.of(tester.element(find.text('borrd'))).accent;
    final parts = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(
      [for (final part in parts) (part.text, part.style?.color)],
      [('bor', null), ('r', accent), ('d', null)],
    );
    expect(text.style!.fontFamily, 'Bodoni Moda');
  });

  group('navigation', () {
    for (final (width, sidebar) in [
      (640.0, false),
      (1000.0, false),
      (1001.0, true),
      (1800.0, true),
    ]) {
      testWidgets('at $width px', (tester) async {
        await show(tester, size: Size(width, 900));
        expect(find.byType(Sidebar), sidebar ? findsOneWidget : findsNothing);
        expect(find.byType(TabsBar), sidebar ? findsNothing : findsOneWidget);
      });
    }

    testWidgets('one group is open at a time, that of the page', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('Calendar'), findsNothing);
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Calendar'), findsOneWidget);
      await tester.tap(find.text('Study'));
      await tester.pumpAndSettle();
      expect(find.text('Calendar'), findsNothing);
      await tester.tap(find.text('Study log'));
      await tester.pumpAndSettle();
      expect(find.text('Log page'), findsOneWidget);
      await tester.tap(find.text('Study'));
      await tester.pumpAndSettle();
      expect(find.text('Study log'), findsNothing);
      goTo(tester.element(find.text('Log page')), 'habits');
      await tester.pumpAndSettle();
      expect(find.text('Habits page'), findsOneWidget);
      expect(find.text('Habits'), findsOneWidget);
    });

    testWidgets('settings are at the bottom of the sidebar', (tester) async {
      await show(tester);
      expect(
        tester.getBottomLeft(find.text('Settings')).dy,
        greaterThan(desktop.height - 50),
      );
      // Without room, they follow the other pages.
      await show(tester, size: const Size(1100, 240));
      await tester.scrollUntilVisible(
        find.text('Settings'),
        50,
        scrollable: find
            .descendant(
              of: find.byType(Sidebar),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('closed groups and tabs show badges', (tester) async {
      await show(tester);
      expect(find.text(cap(1234)), findsOneWidget);
      await show(tester, size: phone);
      expect(find.text(cap(1234)), findsOneWidget);
    });

    testWidgets('the sidebar can be hidden, and stays so', (tester) async {
      await show(tester);
      void besideTheLogo(String label) {
        final logo = tester.getRect(find.byType(BorrdLogo));
        final button = tester.getRect(find.bySemanticsLabel(label));
        expect(button.left, inInclusiveRange(logo.right, 220));
        expect((button.center.dy - logo.center.dy).abs(), lessThan(4));
      }

      besideTheLogo('Hide side menu');
      await tapLabel(tester, 'Hide side menu');
      expect(find.byType(Sidebar), findsNothing);
      await show(tester);
      expect(find.byType(Sidebar), findsNothing);
      besideTheLogo('Show side menu');
      await tapLabel(tester, 'Show side menu');
      expect(find.byType(Sidebar), findsOneWidget);
    });

    testWidgets('the tab bar has the pinned pages and More', (tester) async {
      await show(tester, size: phone);
      for (final tab in ['Today', 'Calendar', 'Flashcards', 'Habits', 'More']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('All pages'), findsOneWidget);
      expect(find.text('History'), findsNothing);
      await tester.tap(find.text('Study log'));
      await tester.pumpAndSettle();
      expect(find.text('All pages'), findsNothing);
      expect(find.text('Log page'), findsOneWidget);
    });

    testWidgets('up to four pages can be pinned', (tester) async {
      await show(tester, size: phone);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit bar'));
      await tester.pumpAndSettle();
      List<String> tabs() => containerOf(tester).read(settingsProvider).tabs;

      Finder row(String text) => find.descendant(
        of: find.byKey(const Key('dialog')),
        matching: find.text(text),
      );
      await tester.tap(row('Study log'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tabs(), ['today', 'calendar', 'cards', 'habits']);
      await tester.tap(row('Calendar'));
      await tester.pumpAndSettle();
      await tester.tap(row('Study log'));
      await tester.pumpAndSettle();
      expect(tabs(), ['today', 'cards', 'habits', 'log']);
    });

    testWidgets('a failed change of the bar says so', (tester) async {
      await show(tester, size: phone);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit bar'));
      await tester.pumpAndSettle();
      store.close();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dialog')),
          matching: find.text('Calendar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('could not be saved'), findsOneWidget);
    });

    testWidgets('pinned pages that do not exist are left out and kept', (
      tester,
    ) async {
      await show(tester, size: phone);
      saveSettings(
        tester,
        (s) => s.copyWith(tabs: ['reader', 'today', 'diary']),
      );
      containerOf(tester).read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Diary'), findsNothing);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit bar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Habits'));
      await tester.pumpAndSettle();
      expect(containerOf(tester).read(settingsProvider).tabs, [
        'today',
        'habits',
        'reader',
        'diary',
      ]);
    });
  });

  group('pages', () {
    testWidgets('get their arguments and start afresh', (tester) async {
      await show(tester, size: phone);
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Args null'), findsOneWidget);
      await tester.tap(find.text('Count 0'));
      await tester.pumpAndSettle();
      // A second tap in the navigation loses nothing.
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Count 1'), findsOneWidget);
      await tester.tap(find.text('Again'));
      await tester.pumpAndSettle();
      expect(find.text('Args 7'), findsOneWidget);
      expect(find.text('Count 0'), findsOneWidget);
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('Args null'), findsOneWidget);
    });

    testWidgets('keep their state when the window is resized', (tester) async {
      await show(tester, size: phone);
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Count 0'));
      await tester.pumpAndSettle();
      for (final size in [tablet, desktop, phone]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('Count 1'), findsOneWidget, reason: '$size');
      }
      await tapLabel(tester, 'More pages');
      tester.view.physicalSize = desktop;
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 760));
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Hide side menu');
      expect(find.text('Count 1'), findsOneWidget);
    });

    testWidgets('unknown ids do nothing', (tester) async {
      await show(tester);
      goTo(tester.element(find.text('Title a')), 'reader');
      await tester.pumpAndSettle();
      expect(find.text('Title a'), findsOneWidget);
    });

    testWidgets('one that scrolls by itself gets the height', (tester) async {
      await show(tester);
      goTo(tester.element(find.text('Title a')), 'planner');
      await tester.pumpAndSettle();
      expect(find.text('Planner list'), findsOneWidget);
    });

    testWidgets('the app opens on the start page', (tester) async {
      await show(tester);
      saveSettings(tester, (s) => s.copyWith(startPage: 'habits'));
      await tester.pumpAndSettle();
      expect(find.text('Title a'), findsOneWidget);
      await show(tester);
      expect(find.text('Habits page'), findsOneWidget);
      saveSettings(tester, (s) => s.copyWith(startPage: 'reader'));
      await show(tester);
      expect(find.text('Title a'), findsOneWidget);
    });
  });

  testWidgets('nothing scrolls behind the clock of a phone', (tester) async {
    await pumpAt(
      tester,
      const Shell(),
      overrides: [modulesProvider.overrideWithValue(testModules)],
    );
    final strip = find.byKey(const Key('behind status bar'));
    expect(strip, findsNothing);
    tester.view.padding = const FakeViewPadding(top: 40);
    await tester.pumpAndSettle();
    expect(tester.getRect(strip), const Rect.fromLTWH(0, 0, 390, 40));
    // It is in front of the page.
    final all = tester.allWidgets.toList();
    expect(
      all.indexOf(tester.widget(strip)),
      greaterThan(all.indexWhere((w) => w is SingleChildScrollView)),
    );
  });

  testWidgets('back closes dialogs, returns to the start page, then leaves', (
    tester,
  ) async {
    await show(tester, size: phone);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Quick capture');
    expect(find.text('Save to inbox'), findsOneWidget);
    expect(await goBack(tester), isFalse);
    expect(find.text('Save to inbox'), findsNothing);
    expect(find.text('Calendar page'), findsOneWidget);
    expect(await goBack(tester), isFalse);
    expect(find.text('Title a'), findsOneWidget);
    await tester.tap(find.text('Edit layout'));
    await tester.pumpAndSettle();
    expect(await goBack(tester), isFalse);
    expect(find.text('Edit layout'), findsOneWidget);
    expect(await goBack(tester), isTrue);
  });

  group('private content', () {
    testWidgets('is hidden everywhere and comes back', (tester) async {
      await show(tester, size: phone);
      expect(find.text('Title diary'), findsOneWidget);
      goTo(tester.element(find.text('Title a')), 'diary');
      await tester.pumpAndSettle();
      expect(find.text('Diary page'), findsOneWidget);

      containerOf(tester).read(privateHiddenProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('Diary page'), findsNothing);
      expect(find.text('Title a'), findsOneWidget);
      expect(find.text('Title diary'), findsNothing);
      await tester.tap(find.text('Edit layout'));
      await tester.pumpAndSettle();
      expect(find.text('Block diary'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      goTo(tester.element(find.text('Title a')), 'diary');
      await tester.pumpAndSettle();
      expect(find.text('Diary page'), findsNothing);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Diary'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Search');
      await tester.enterText(find.byType(TextField), 'e');
      await tester.pumpAndSettle();
      expect(find.textContaining('Secret'), findsNothing);
      expect(find.text('Diary'), findsNothing);
    });
  });

  group('search', () {
    testWidgets('opens with Ctrl K, Cmd K and slash', (tester) async {
      await show(tester);
      for (final modifier in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.metaLeft,
      ]) {
        await pressWith(tester, modifier, LogicalKeyboardKey.keyK);
        expect(find.text('Open with'), findsOneWidget);
        // Again while it is open: still only one.
        await pressWith(tester, modifier, LogicalKeyboardKey.keyK);
        expect(find.text('Open with'), findsOneWidget);
        await press(tester, LogicalKeyboardKey.escape);
        expect(find.text('Open with'), findsNothing);
      }
      await press(tester, LogicalKeyboardKey.slash);
      expect(find.text('Open with'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
    });

    testWidgets('no shortcut works while the shell is covered', (tester) async {
      await pumpAt(
        tester,
        const TickerMode(enabled: false, child: Shell()),
        size: desktop,
        store: store,
      );
      await press(tester, LogicalKeyboardKey.slash);
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
      );
      expect(find.text('Open with'), findsNothing);
    });

    testWidgets('slash is typed in a text field, and ignored in dialogs', (
      tester,
    ) async {
      await show(tester);
      goTo(tester.element(find.text('Title a')), 'calendar');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.slash);
      expect(find.text('Open with'), findsNothing);
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
      );
      expect(find.text('Open with'), findsOneWidget);
    });

    testWidgets('arrows and Enter open a result with its arguments', (
      tester,
    ) async {
      await show(tester);
      await press(tester, LogicalKeyboardKey.slash);
      await tester.enterText(find.byType(TextField), 'LECT');
      await tester.pumpAndSettle();
      expect(find.text('Events · 5 of 7'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Open with'), findsNothing);
      expect(find.text('Args 2'), findsOneWidget);
    });

    testWidgets('finds pages, actions and captured items', (tester) async {
      await show(tester);
      containerOf(tester)
          .read(inboxItemRepoProvider)
          .save(
            const InboxItem(id: '', text: 'Buy a calculator'),
            message: 'Test',
          );
      await press(tester, LogicalKeyboardKey.slash);
      expect(find.text('New event'), findsOneWidget);
      expect(find.text('Quick capture'), findsOneWidget);
      expect(find.text('Lecture 1'), findsNothing);
      await tester.enterText(find.byType(TextField), 'hist');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('History page'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.slash);
      await tester.enterText(find.byType(TextField), 'calculator');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Sort this item'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);

      await press(tester, LogicalKeyboardKey.slash);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Nothing matches “zzz”.'), findsOneWidget);
    });
  });

  group('fits', () {
    testWidgets('everywhere', (tester) async {
      useStore(store);
      await expectNoOverflowEverywhere(tester, (_) => const Shell());
    });

    testWidgets('with the keyboard open', (tester) async {
      await show(tester, size: phone);
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 400);
      await tester.pumpAndSettle();
      expect(find.byType(TabsBar), findsNothing);
      expect(find.text('Args null'), findsOneWidget);
      await tapLabel(tester, 'Search');
      expect(tester.takeException(), isNull);
    });

    for (final size in [phone, tablet, desktop]) {
      testWidgets('dialogs at ${size.width} with large text', (tester) async {
        await show(tester, size: size, textScale: 1.6);
        for (final label in ['Search', 'Quick capture']) {
          await tapLabel(tester, label);
          expect(tester.takeException(), isNull, reason: label);
          await press(tester, LogicalKeyboardKey.escape);
        }
        if (size != desktop) {
          await tapLabel(tester, 'More pages');
          await tester.tap(find.text('Edit bar'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  });
}
