import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_drafts.dart';
import 'package:borrd/platform/biometrics.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:borrd/shell/lock_panel.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/lock.dart';
import '../helpers/pump.dart';
import 'shell_helpers.dart';

void main() {
  late FakeClock clock;
  late FakeSystem system;
  late LockController lock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    system = FakeSystem(clock);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
  });

  Future<void> to(WidgetTester tester, AppLifecycleState state) async {
    tester.binding.handleAppLifecycleStateChanged(state);
  }

  /// Starts the app as `main` does, up to the end of its first frame.
  Future<void> start(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
    bool testPages = true,
  }) async {
    await loadFonts(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    lock = system.newLock();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          storeProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          lockedPages,
          if (testPages) modulesProvider.overrideWithValue(testModules),
          ...system.overrides(lock: lock),
        ],
        child: const BorrdApp(),
      ),
    );
  }

  /// The same, with the lock read.
  Future<void> open(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
    bool testPages = true,
  }) async {
    await start(tester, size: size, textScale: textScale, testPages: testPages);
    await tester.pumpAndSettle();
  }

  /// To the background, as far as phones and computers go before they stop.
  Future<void> hide(WidgetTester tester) async {
    await to(tester, AppLifecycleState.inactive);
    await tester.pump();
    await to(tester, AppLifecycleState.hidden);
    await tester.pump();
  }

  /// Back in view, before any frame is drawn.
  Future<void> show(WidgetTester tester) async {
    await to(tester, AppLifecycleState.inactive);
  }

  Future<void> resume(WidgetTester tester) async {
    await to(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  Future<void> leaveAndReturn(WidgetTester tester) async {
    await hide(tester);
    await show(tester);
    await tester.pump();
    await resume(tester);
  }

  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.sendKeyEvent(
        LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(digit)),
        character: digit,
      );
    }
    await tester.pumpAndSettle();
  }

  final title = find.text('borrd is locked');
  final content = find.text('Good morning');

  /// What is on the screen, dot by dot.
  Future<Uint8List> picture(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final view = tester.binding.renderViews.single;
        // ignore: invalid_use_of_protected_member
        final layer = view.layer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & view.size);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

  Future<void> openPage(WidgetTester tester, String page) async {
    goTo(tester.element(find.byType(PageHost)), page);
    await tester.pumpAndSettle();
  }

  group('at the start', () {
    testWidgets('nothing shows in any frame before the lock is known', (
      tester,
    ) async {
      await system.setPin('1234');
      final read = Completer<void>();
      // The PIN is there, but reading it takes a while.
      final slow = _SlowStore(system.store, read.future);
      final used = LockController(
        store: slow,
        biometrics: system.biometrics,
        clock: clock,
      );
      await loadFonts(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
            lockedPages,
            modulesProvider.overrideWithValue(testModules),
            ...system.overrides(lock: used),
          ],
          child: const BorrdApp(),
        ),
      );
      Future<void> expectBlank() async {
        final dots = (await picture(tester)).buffer.asUint32List();
        expect(dots.toSet(), hasLength(1));
        expect(find.byType(LockPanel), findsNothing);
      }

      await expectBlank();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await expectBlank();
      }
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Checking the app lock'), findsOneWidget);
      expect(content, findsNothing);
      read.complete();
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(content, findsNothing);
    });

    testWidgets('it is locked with a PIN, and opens with it', (tester) async {
      await system.setPin('1234');
      await start(tester);
      for (var i = 0; i < 5; i++) {
        expect(content, findsNothing);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(title, findsOneWidget);
      await typePin(tester, '1235');
      expect(find.text('Wrong PIN.'), findsOneWidget);
      expect(content, findsNothing);
      await typePin(tester, '1234');
      expect(title, findsNothing);
      expect(content, findsOneWidget);
    });

    testWidgets('it is open without a PIN', (tester) async {
      await open(tester);
      expect(content, findsOneWidget);
      await leaveAndReturn(tester);
      expect(content, findsOneWidget);
    });
  });

  group('coming back', () {
    for (final (delay, short, long) in [
      (RelockDelay.none, null, Duration.zero),
      (
        RelockDelay.oneMinute,
        const Duration(seconds: 59),
        const Duration(minutes: 1),
      ),
      (
        RelockDelay.fiveMinutes,
        const Duration(minutes: 4, seconds: 59),
        const Duration(minutes: 5),
      ),
    ]) {
      testWidgets('locks before the first frame: ${delay.name}', (
        tester,
      ) async {
        await system.setPin('1234', delay: delay);
        await open(tester);
        await typePin(tester, '1234');
        expect(content, findsOneWidget);
        if (short != null) {
          await hide(tester);
          clock.advance(short);
          await show(tester);
          await tester.pump();
          await resume(tester);
          expect(content, findsOneWidget);
        }
        await hide(tester);
        clock.advance(long);
        await show(tester);
        // The very first frame.
        await tester.pump();
        expect(content, findsNothing);
        expect(title, findsOneWidget);
        await resume(tester);
        expect(content, findsNothing);
        await typePin(tester, '1234');
        expect(content, findsOneWidget);
      });
    }
  });

  group('while away', () {
    for (final scope in LockScope.values) {
      testWidgets('nothing can be seen: ${scope.name}', (tester) async {
        // Long enough not to lock, so that only the cover hides the content.
        await system.setPin(
          '1234',
          scope: scope,
          delay: RelockDelay.fiveMinutes,
        );
        await open(tester);
        if (scope == LockScope.app) await typePin(tester, '1234');
        await hide(tester);
        final today = await picture(tester);
        await show(tester);
        await resume(tester);
        final open_ = await picture(tester);
        expect(listEquals(open_, today), isFalse);
        await openPage(tester, 'calendar');
        await hide(tester);
        expect(listEquals(await picture(tester), today), isTrue);
        await show(tester);
        await resume(tester);
        expect(find.text('Calendar page').hitTestable(), findsOneWidget);
      }, variant: _phoneAndComputer);
    }

    testWidgets('a phone is covered as soon as it is inactive', (tester) async {
      await system.setPin('1234', delay: RelockDelay.fiveMinutes);
      await open(tester);
      await typePin(tester, '1234');
      expect(content.hitTestable(), findsOneWidget);
      await to(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(content.hitTestable(), findsNothing);
      await resume(tester);
      expect(content.hitTestable(), findsOneWidget);
    });

    testWidgets('a computer stays readable beside another window', (
      tester,
    ) async {
      await system.setPin('1234');
      await open(tester);
      await typePin(tester, '1234');
      await to(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(content.hitTestable(), findsOneWidget);
      await resume(tester);
      expect(content.hitTestable(), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('without a PIN nothing is covered', (tester) async {
      await open(tester);
      await to(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(content.hitTestable(), findsOneWidget);
      await resume(tester);
    });
  });

  group('what is below', () {
    /// Opens a page with a dialog over it, both with unsaved text, and locks.
    Future<void> lockWithDialog(WidgetTester tester) async {
      await system.setPin('1234');
      await open(tester, size: desktop);
      await typePin(tester, '1234');
      await openPage(tester, 'calendar');
      await tester.enterText(find.byType(EditableText), 'On the page');
      showBorrdDialog<void>(
        tester.element(find.byType(PageHost)),
        title: 'Edit',
        builder: (_) => const Field(label: 'Name', child: TextInput()),
      ).ignore();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'In the dialog');
      tester
          .state<EditableTextState>(find.byType(EditableText).last)
          .widget
          .controller
          .selection = const TextSelection.collapsed(
        offset: 6,
      );
      await tester.pumpAndSettle();
      await leaveAndReturn(tester);
      expect(title, findsOneWidget);
    }

    testWidgets('a dialog is covered, and keeps its text and focus', (
      tester,
    ) async {
      await lockWithDialog(tester);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('In the dialog'), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      await typePin(tester, '1234');
      expect(title, findsNothing);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('On the page'), findsOneWidget);
      final field = tester
          .state<EditableTextState>(find.byType(EditableText).last)
          .widget;
      expect(field.controller.text, 'In the dialog');
      expect(field.controller.selection.baseOffset, 6);
      expect(field.focusNode.hasPrimaryFocus, isTrue);
    }, variant: _phoneAndComputer);

    testWidgets('the focus also comes back after locking with a button', (
      tester,
    ) async {
      await system.setPin('1234');
      await open(tester, size: desktop);
      await typePin(tester, '1234');
      await openPage(tester, 'calendar');
      await tester.enterText(find.byType(EditableText), 'On the page');
      lock.lockNow();
      await tester.pumpAndSettle();
      await typePin(tester, '1234');
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'On the page');
      expect(field.focusNode.hasPrimaryFocus, isTrue);
    }, variant: _phoneAndComputer);

    testWidgets('the focus comes back when the lock closes on return', (
      tester,
    ) async {
      await system.setPin('1234', delay: RelockDelay.oneMinute);
      await open(tester, size: desktop);
      await typePin(tester, '1234');
      await openPage(tester, 'calendar');
      await tester.enterText(find.byType(EditableText), 'On the page');
      await hide(tester);
      clock.advance(const Duration(minutes: 1));
      await show(tester);
      await tester.pump();
      await resume(tester);
      await typePin(tester, '1234');
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.selection.isCollapsed, isTrue);
      expect(field.focusNode.hasPrimaryFocus, isTrue);
    }, variant: _phoneAndComputer);

    testWidgets('the focus survives being away twice', (tester) async {
      await lockWithDialog(tester);
      await leaveAndReturn(tester);
      await typePin(tester, '1234');
      final field = tester.widget<EditableText>(find.byType(EditableText).last);
      expect(field.focusNode.hasPrimaryFocus, isTrue);
    }, variant: _phoneAndComputer);

    testWidgets('typing does not reach it', (tester) async {
      await lockWithDialog(tester);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await typePin(tester, '1234');
      expect(find.text('In the dialog'), findsOneWidget);
    }, variant: _phoneAndComputer);

    testWidgets('nothing below can take the focus', (tester) async {
      await lockWithDialog(tester);
      final field = tester.widget<EditableText>(
        find.byType(EditableText, skipOffstage: false).last,
      );
      // As something below might do later, such as after loading.
      field.focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(field.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await typePin(tester, '1234');
      expect(title, findsNothing);
    }, variant: _phoneAndComputer);

    testWidgets('shortcuts do nothing', (tester) async {
      await system.setPin('1234');
      await open(tester, size: desktop);
      for (final modifier in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.metaLeft,
      ]) {
        await pressWith(tester, modifier, LogicalKeyboardKey.keyK);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '/');
      await tester.pumpAndSettle();
      await typePin(tester, '1234');
      expect(find.byKey(const Key('dialog')), findsNothing);
      expect(content, findsOneWidget);
      // The same key works when open.
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
      );
      expect(find.byKey(const Key('dialog')), findsOneWidget);
    });

    testWidgets('Escape does not close the dialog', (tester) async {
      await lockWithDialog(tester);
      await press(tester, LogicalKeyboardKey.escape);
      await typePin(tester, '1234');
      expect(find.text('In the dialog'), findsOneWidget);
    });

    testWidgets('Tab stays on the lock screen', (tester) async {
      await lockWithDialog(tester);
      final panel = tester.element(find.byType(LockPanel));
      final reached = <FocusNode>{};
      for (var i = 0; i < 40; i++) {
        i < 25
            ? await press(tester, LogicalKeyboardKey.tab)
            : await pressWith(
                tester,
                LogicalKeyboardKey.shiftLeft,
                LogicalKeyboardKey.tab,
              );
        final node = FocusManager.instance.primaryFocus!;
        var inside = false;
        node.context!.visitAncestorElements((element) {
          inside = element == panel;
          return !inside;
        });
        expect(inside, isTrue, reason: '$node');
        reached.add(node);
      }
      // Every digit can be reached.
      expect(reached.length, greaterThanOrEqualTo(10));
    }, variant: _phoneAndComputer);

    testWidgets('screen readers only find the lock screen', (tester) async {
      final handle = tester.ensureSemantics();
      await lockWithDialog(tester);
      final labels = _labels(tester);
      expect(labels, contains('borrd is locked'));
      expect(labels.toSet().difference(_lockLabels), isEmpty);
      await typePin(tester, '12');
      expect(_labels(tester), contains('2 of 4 digits'));
      await typePin(tester, '34');
      expect(_labels(tester), contains('Edit'));
      handle.dispose();
    });

    testWidgets('the back button leaves the app and changes nothing', (
      tester,
    ) async {
      await lockWithDialog(tester);
      expect(await goBack(tester), isTrue);
      expect(title, findsOneWidget);
      await typePin(tester, '1234');
      expect(find.text('In the dialog'), findsOneWidget);
      expect(await goBack(tester), isFalse);
      expect(find.text('In the dialog'), findsNothing);
      expect(find.text('Calendar page'), findsOneWidget);
    });
  });

  group('diary only', () {
    testWidgets('the rest opens, and the diary asks for the PIN', (
      tester,
    ) async {
      await system.setPin('1234', scope: LockScope.diary);
      await open(tester, size: desktop);
      expect(content, findsOneWidget);
      expect(title, findsNothing);
      expect(find.text('Title diary'), findsNothing);
      await tester.tap(find.text('Life'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Diary'));
      await tester.pumpAndSettle();
      expect(find.text('Diary page'), findsNothing);
      expect(find.text('Your diary is locked'), findsOneWidget);
      await typePin(tester, '1234');
      expect(find.text('Diary page'), findsOneWidget);
      await openPage(tester, 'today');
      expect(find.text('Title diary'), findsOneWidget);
    });

    testWidgets('it can be left without the PIN', (tester) async {
      await system.setPin('1234', scope: LockScope.diary);
      await open(tester);
      await openPage(tester, 'diary');
      await tester.ensureVisible(find.text('Back to Today'));
      await tester.tap(find.text('Back to Today'));
      await tester.pumpAndSettle();
      expect(content, findsOneWidget);
    });

    testWidgets('coming back hides the diary in the first frame', (
      tester,
    ) async {
      await system.setPin(
        '1234',
        scope: LockScope.diary,
        delay: RelockDelay.oneMinute,
      );
      await open(tester);
      await openPage(tester, 'diary');
      await typePin(tester, '1234');
      expect(find.text('Diary page'), findsOneWidget);
      await hide(tester);
      clock.advance(const Duration(minutes: 1));
      await show(tester);
      await tester.pump();
      expect(find.text('Diary page'), findsNothing);
      expect(find.text('Your diary is locked'), findsOneWidget);
      await resume(tester);
      await typePin(tester, '1234');
      expect(find.text('Diary page'), findsOneWidget);
    });

    testWidgets('the start page can be the locked diary', (tester) async {
      await system.setPin('1234', scope: LockScope.diary);
      final container = ProviderContainer(
        overrides: [
          storeProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(settingsRepoProvider)
          .save(
            container.read(settingsProvider).copyWith(startPage: 'diary'),
            message: 'Test',
          );
      await start(tester);
      for (var i = 0; i < 5; i++) {
        expect(find.text('Diary page'), findsNothing);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Your diary is locked'), findsOneWidget);
    });

    testWidgets('text being written in the real diary is not lost', (
      tester,
    ) async {
      await system.setPin('1234', scope: LockScope.diary);
      await open(tester, testPages: false);
      await openPage(tester, 'diary');
      await typePin(tester, '1234');
      await tester.enterText(find.byType(EditableText).first, 'Dear diary');
      await tester.pump();
      await leaveAndReturn(tester);
      expect(find.textContaining('Dear diary'), findsNothing);
      expect(find.text('Your diary is locked'), findsOneWidget);
      await typePin(tester, '1234');
      expect(find.text('Dear diary'), findsOneWidget);
      final entries = ProviderScope.containerOf(
        tester.element(find.byType(PageHost)),
      ).read(diaryListProvider);
      expect([for (final DiaryEntry e in entries) e.text], ['Dear diary']);
    });
  });

  group('wrong PINs', () {
    testWidgets('the wait counts down, and then a PIN is accepted', (
      tester,
    ) async {
      await system.setPin('1234');
      await open(tester);
      for (var i = 0; i < 4; i++) {
        await typePin(tester, '0000');
        expect(find.text('Wrong PIN.'), findsOneWidget);
      }
      Future<void> second() async {
        clock.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1, milliseconds: 2));
      }

      for (final digit in '0000'.split('')) {
        await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: digit);
      }
      await tester.pump();
      await tester.pump();
      expect(find.text('Too many wrong PINs.'), findsOneWidget);
      expect(find.text('Try again in 0:30'), findsOneWidget);
      await second();
      expect(find.text('Try again in 0:29'), findsOneWidget);
      await second();
      expect(find.text('Try again in 0:28'), findsOneWidget);
      // Neither the keys nor the pad take a digit.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
      await tester.tap(find.text('1'), warnIfMissed: false);
      await tester.pump();
      expect(find.bySemanticsLabel('0 of 4 digits'), findsOneWidget);
      for (var i = 0; i < 28; i++) {
        await second();
      }
      expect(find.textContaining('Try again in'), findsNothing);
      await typePin(tester, '1234');
      expect(content, findsOneWidget);
    });

    testWidgets('the wait goes on after a restart', (tester) async {
      await system.setPin('1234');
      await open(tester);
      for (var i = 0; i < 4; i++) {
        await typePin(tester, '0000');
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.pump();
      clock.advance(const Duration(seconds: 10));
      await start(tester);
      await tester.pump();
      await tester.pump();
      expect(find.text('Try again in 0:20'), findsOneWidget);
      // Ends the timer.
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('the keyboard after a start', () {
    Future<void> expectTab(WidgetTester tester) async {
      await press(tester, LogicalKeyboardKey.tab);
      final shell = tester.element(find.byType(Shell));
      final reached = <FocusNode>{};
      for (var i = 0; i < 4; i++) {
        final node = FocusManager.instance.primaryFocus!;
        expect(node, isNot(isA<FocusScopeNode>()));
        var inside = false;
        node.context!.visitAncestorElements((element) {
          inside = element == shell;
          return !inside;
        });
        expect(inside, isTrue, reason: '$node');
        reached.add(node);
        await press(tester, LogicalKeyboardKey.tab);
      }
      expect(reached, hasLength(4));
    }

    testWidgets('Tab works without a PIN', (tester) async {
      await open(tester, size: desktop);
      await expectTab(tester);
    }, variant: _phoneAndComputer);

    testWidgets('Tab works with a diary lock', (tester) async {
      await system.setPin('1234', scope: LockScope.diary);
      await open(tester, size: desktop);
      await expectTab(tester);
    }, variant: _phoneAndComputer);

    testWidgets('Tab works after unlocking', (tester) async {
      await system.setPin('1234');
      await open(tester, size: desktop);
      await typePin(tester, '1234');
      await expectTab(tester);
      await leaveAndReturn(tester);
      await typePin(tester, '1234');
      await press(tester, LogicalKeyboardKey.tab);
      expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
    }, variant: _phoneAndComputer);
  });

  testWidgets('a half-typed PIN is forgotten when the app is left', (
    tester,
  ) async {
    await system.setPin('1234');
    await open(tester);
    await typePin(tester, '0000');
    await typePin(tester, '12');
    await leaveAndReturn(tester);
    expect(find.bySemanticsLabel('0 of 4 digits'), findsOneWidget);
    expect(find.text('Wrong PIN.'), findsNothing);
    await typePin(tester, '1234');
    expect(content, findsOneWidget);
  });

  testWidgets('locking again right after an unlock keeps the focus', (
    tester,
  ) async {
    await system.setPin('1234');
    await open(tester, size: desktop);
    await typePin(tester, '1234');
    await openPage(tester, 'calendar');
    await tester.enterText(find.byType(EditableText), 'On the page');
    lock.lockNow();
    await tester.pumpAndSettle();
    await lock.unlockWithPin('1234');
    lock.lockNow(); // Before any frame.
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    await typePin(tester, '1234');
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasPrimaryFocus, isTrue);
  }, variant: _phoneAndComputer);

  group('without the window focus', () {
    /// Passes [time] on the clock and in timers, in short steps.
    Future<void> pass(WidgetTester tester, Duration time) async {
      const step = Duration(seconds: 1);
      for (var done = Duration.zero; done < time; done += step) {
        clock.advance(step);
        system.uptime += step;
        await tester.pump(step);
      }
    }

    for (final (delay, minutes) in [
      (RelockDelay.none, 1),
      (RelockDelay.oneMinute, 1),
      (RelockDelay.fiveMinutes, 5),
    ]) {
      testWidgets('a computer locks in view: ${delay.name}', (tester) async {
        await system.setPin('1234', delay: delay);
        await open(tester, size: desktop);
        await typePin(tester, '1234');
        await to(tester, AppLifecycleState.inactive);
        await pass(
          tester,
          Duration(minutes: minutes) - const Duration(seconds: 2),
        );
        expect(content, findsOneWidget);
        await pass(tester, const Duration(seconds: 3));
        expect(content, findsNothing);
        expect(title, findsOneWidget);
        await resume(tester);
        await typePin(tester, '1234');
        expect(content, findsOneWidget);
        await pass(tester, Duration(minutes: minutes + 1));
        expect(content, findsOneWidget, reason: 'it has the focus');
      }, variant: TargetPlatformVariant.desktop());
    }

    testWidgets(
      'a phone does not lock for that',
      (tester) async {
        await system.setPin('1234');
        await open(tester);
        await typePin(tester, '1234');
        await to(tester, AppLifecycleState.inactive);
        await pass(tester, const Duration(minutes: 2));
        await resume(tester);
        expect(content, findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets('the lock screen says what applies', (tester) async {
      await system.setPin('1234');
      await open(tester);
      final phone = defaultTargetPlatform == TargetPlatform.android;
      expect(
        find.textContaining('1 minute without'),
        phone ? findsNothing : findsOneWidget,
      );
    }, variant: _phoneAndComputer);
  });

  group('locking from search', () {
    Future<void> search(WidgetTester tester) async {
      await pressWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
      );
      expect(find.text('Quick capture'), findsWidgets);
    }

    testWidgets('it is not offered without a PIN', (tester) async {
      await open(tester, size: desktop);
      await search(tester);
      expect(find.textContaining('Lock the'), findsNothing);
    });

    testWidgets('it locks the app', (tester) async {
      await system.setPin('1234', delay: RelockDelay.fiveMinutes);
      await open(tester, size: desktop);
      await typePin(tester, '1234');
      await search(tester);
      await tester.tap(find.text('Lock the app'));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
    });

    testWidgets('or only the diary, while that is open', (tester) async {
      await system.setPin('1234', scope: LockScope.diary);
      await open(tester, size: desktop);
      await search(tester);
      expect(find.textContaining('Lock the'), findsNothing);
      await press(tester, LogicalKeyboardKey.escape);
      await openPage(tester, 'diary');
      await typePin(tester, '1234');
      await search(tester);
      await tester.tap(find.text('Lock the diary'));
      await tester.pumpAndSettle();
      expect(find.text('Your diary is locked'), findsOneWidget);
    });
  });

  group('biometrics', () {
    testWidgets('are offered once by themselves, then by a button', (
      tester,
    ) async {
      system.biometrics.result = BiometricResult.cancelled;
      await system.setPin('1234');
      await open(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(system.biometrics.prompts, 1);
      expect(title, findsOneWidget);
      system.biometrics.result = BiometricResult.success;
      await tester.tap(find.text('Unlock with fingerprint or face'));
      await tester.pumpAndSettle();
      expect(system.biometrics.prompts, 2);
      expect(content, findsOneWidget);
    });

    testWidgets('are offered again on each return, when it is visible', (
      tester,
    ) async {
      system.biometrics.result = BiometricResult.cancelled;
      await system.setPin('1234');
      await open(tester);
      await typePin(tester, '1234');
      await hide(tester);
      await tester.pump();
      expect(system.biometrics.prompts, 1);
      system.biometrics.result = BiometricResult.success;
      await show(tester);
      await tester.pump();
      await resume(tester);
      expect(system.biometrics.prompts, 2);
      expect(content, findsOneWidget);
    });

    testWidgets('are not offered again when the prompt hid the app', (
      tester,
    ) async {
      final closed = Completer<void>();
      system.biometrics
        ..result = BiometricResult.cancelled
        ..open = closed.future;
      await system.setPin('1234');
      await open(tester);
      expect(system.biometrics.prompts, 1);
      await hide(tester);
      closed.complete();
      await tester.pump();
      await show(tester);
      await resume(tester);
      expect(system.biometrics.prompts, 1);
      expect(title, findsOneWidget);
    });

    testWidgets('are not mentioned where there are none', (tester) async {
      await system.setPin('1234');
      await open(tester);
      expect(system.biometrics.prompts, 0);
      expect(find.textContaining('fingerprint'), findsNothing);
      expect(find.text('Enter your PIN'), findsOneWidget);
    });
  });

  group('an unreadable PIN', () {
    const path = '/home/me/.local/share/borrd/secure_store/app_lock.stored';

    testWidgets('a locked keyring only needs unlocking', (tester) async {
      await system.setPin('1234');
      system.store
        ..problem = 'The system keyring is locked. Unlock it and try again.'
        ..temporary = true
        ..mark = path;
      await open(tester);
      expect(content, findsNothing);
      expect(find.textContaining('keyring is locked'), findsOneWidget);
      expect(find.textContaining('Delete this file'), findsNothing);
      system.store.problem = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN'), findsOneWidget);
      await typePin(tester, '1234');
      expect(content, findsOneWidget);
    });

    testWidgets('a lost PIN shows how to reset, as text', (tester) async {
      await system.setPin('1234');
      system.store
        ..problem = 'The system keyring lost a value that borrd saved.'
        ..mark = path;
      await open(tester);
      expect(content, findsNothing);
      expect(find.textContaining('lost a value'), findsOneWidget);
      final step = find.textContaining(path);
      expect(step, findsOneWidget);
      expect(
        find.ancestor(of: step, matching: find.byType(Pressable)),
        findsNothing,
      );
      // It can be selected, to copy it.
      await tester.longPress(step);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('a damaged PIN shows how to remove it, as text', (
      tester,
    ) async {
      await system.setPin('1234');
      system.store
        ..values.updateAll((_, _) => 'damaged')
        ..mark = path;
      await open(tester);
      expect(find.textContaining('damaged'), findsOneWidget);
      // The entry first: the file alone would come back.
      final id = RegExp('APPLICATION_ID "(.*)"')
          .firstMatch(File('linux/CMakeLists.txt').readAsStringSync())![1];
      final entry = find.textContaining('“$id/FlutterSecureStorage”');
      final file = find.textContaining(path);
      expect(tester.getTopLeft(entry).dy, lessThan(tester.getTopLeft(file).dy));
      for (final step in [entry, file]) {
        expect(
          find.ancestor(of: step, matching: find.byType(Pressable)),
          findsNothing,
        );
      }
      // What the steps lead to.
      system.store
        ..values.clear()
        ..mark = null;
      await open(tester);
      expect(content, findsOneWidget);
    });

    testWidgets('biometrics open it, so no reset is shown', (tester) async {
      system.biometrics.result = BiometricResult.cancelled;
      await system.setPin('1234');
      system.store
        ..problem = 'The secure storage of this device lost a value.'
        ..mark = path;
      await open(tester);
      expect(find.textContaining(path), findsNothing);
      system.biometrics.result = BiometricResult.success;
      await tester.tap(find.text('Unlock with fingerprint or face'));
      await tester.pumpAndSettle();
      expect(content, findsOneWidget);
    });

    testWidgets('in the diary scope it stays closed too', (tester) async {
      await system.setPin('1234', scope: LockScope.diary);
      system.store
        ..problem = 'The system keyring is locked. Unlock it and try again.'
        ..temporary = true;
      await open(tester);
      // The scope is stored with the PIN, so it is not known either.
      expect(content, findsNothing);
    });
  });

  group('entering the PIN', () {
    testWidgets('by touch, with delete', (tester) async {
      await system.setPin('1204');
      await open(tester);
      for (final key in ['1', '2', '3']) {
        await tester.tap(find.text(key));
        await tester.pump();
      }
      await tapLabel(tester, 'Delete');
      for (final key in ['0', '4']) {
        await tester.tap(find.text(key));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(content, findsOneWidget);
    });

    testWidgets('with the number pad and Backspace', (tester) async {
      await system.setPin('7890');
      await open(tester);
      for (final key in [
        LogicalKeyboardKey.numpad7,
        LogicalKeyboardKey.numpad8,
        LogicalKeyboardKey.numpad1,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.numpad9,
        LogicalKeyboardKey.numpad0,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(content, findsOneWidget);
    }, variant: _phoneAndComputer);

    testWidgets('with Tab and Enter on the pad', (tester) async {
      await system.setPin('1111');
      await open(tester);
      await press(tester, LogicalKeyboardKey.tab);
      for (var i = 0; i < 4; i++) {
        await press(tester, LogicalKeyboardKey.enter);
      }
      expect(content, findsOneWidget);
    }, variant: _phoneAndComputer);

    testWidgets('the screen reader tells the count, never the digits', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await system.setPin('1234');
      await open(tester);
      final before = _labels(tester).where((l) => l == '7').length;
      await typePin(tester, '77');
      final labels = _labels(tester);
      expect(labels, contains('2 of 4 digits'));
      // Only the key itself has the digit.
      expect(labels.where((l) => l.contains('7')).length, before);
      expect(before, 1);
      handle.dispose();
    });
  });

  group('fits', () {
    for (final size in [const Size(320, 568), phone, desktop]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${size.width.toInt()} px, text x$scale', (tester) async {
          await system.setPin('1234', scope: LockScope.app);
          system.biometrics.result = BiometricResult.cancelled;

          /// Everything can be scrolled to and is within the sides.
          Future<void> check(Finder last) async {
            expect(tester.takeException(), isNull);
            for (final text in tester.renderObjectList<RenderParagraph>(
              find.descendant(
                of: find.byType(LockPanel),
                matching: find.byType(RichText),
              ),
            )) {
              final rect = text.localToGlobal(Offset.zero) & text.size;
              expect(rect.left, greaterThanOrEqualTo(0));
              expect(rect.right, lessThanOrEqualTo(size.width));
              expect(text.didExceedMaxLines, isFalse);
            }
            await tester.ensureVisible(last);
            await tester.pumpAndSettle();
            expect(last.hitTestable(), findsOneWidget);
          }

          await open(tester, size: size, textScale: scale);
          await check(find.text('0'));
          await check(find.textContaining('Locks again'));

          system.biometrics.result = BiometricResult.unavailable;
          system.store
            ..problem = 'The system keyring lost a value that borrd saved.'
            ..mark = '/home/someone/.local/share/${'long_name/' * 12}x.stored';
          await open(tester, size: size, textScale: scale);
          await check(find.textContaining('3. Open borrd again'));
          system.store
            ..problem = null
            ..values.clear();

          await system.setPin('1234', scope: LockScope.diary);
          await open(tester, size: size, textScale: scale);
          await openPage(tester, 'diary');
          await check(find.text('0'));
          await check(find.text('Back to Today'));
        });
      }
    }
  });
}

final _phoneAndComputer = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.linux,
});

const _lockLabels = {
  'App locked',
  'borrd is locked',
  'Enter your PIN',
  '0 of 4 digits',
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '0',
  'Delete',
  'Locks again as soon as borrd goes to the background.',
};

/// Every label that a screen reader can find.
List<String> _labels(WidgetTester tester) {
  final labels = <String>[];
  bool visit(SemanticsNode node) {
    if (node.label.isNotEmpty) labels.add(node.label);
    if (node.value.isNotEmpty) labels.add(node.value);
    node.visitChildren(visit);
    return true;
  }

  visit(
    tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return labels;
}

class _SlowStore implements SecureStore {
  _SlowStore(this.store, this.ready);

  final SecureStore store;
  final Future<void> ready;

  @override
  Future<String?> read(String key) async {
    await ready;
    return store.read(key);
  }

  @override
  Future<void> write(String key, String? value) => store.write(key, value);

  @override
  Future<String?> markPath(String key) => store.markPath(key);
}
