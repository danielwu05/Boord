import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/settings/privacy_section.dart';
import 'package:borrd/platform/biometrics.dart';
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
  late LockController lock;
  late Store store;

  setUp(() {
    clock = FakeClock(testTime);
    system = FakeSystem(clock);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
  });

  Future<void> show(WidgetTester tester) async {
    lock = system.newLock();
    await lock.load();
    await pumpAt(
      tester,
      const SingleChildScrollView(child: PrivacySection()),
      store: store,
      clock: clock,
      overrides: system.overrides(lock: lock),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.descendant(
    of: find.widgetWithText(Field, label),
    matching: find.byType(EditableText),
  );

  /// Whether another start of the app opens with [pin].
  Future<bool> opensWith(String pin) async {
    final next = system.newLock();
    addTearDown(next.dispose);
    await next.load();
    return next.hasPin && (await next.unlockWithPin(pin)).ok;
  }

  testWidgets('setting a PIN turns the lock on and shows its choices', (
    tester,
  ) async {
    await show(tester);
    expect(find.text('What to lock'), findsNothing);
    expect(find.textContaining('does not encrypt'), findsOneWidget);
    await tap(tester, 'App lock');
    expect(find.text('Current PIN'), findsNothing);
    await tester.enterText(field('New PIN, 4 digits'), '1234');
    await tester.enterText(field('New PIN again'), '1235');
    await tap(tester, 'Set PIN');
    expect(find.text('The two new PINs are different.'), findsOneWidget);
    expect(lock.hasPin, isFalse);
    await tester.enterText(field('New PIN again'), '1234');
    await tap(tester, 'Set PIN');
    expect(find.text('New PIN again'), findsNothing);
    expect(find.text('What to lock'), findsOneWidget);
    expect(await opensWith('1234'), isTrue);
  });

  testWidgets('says first what a forgotten PIN means', (tester) async {
    await show(tester);
    await tap(tester, 'App lock');
    expect(find.textContaining('cannot be recovered'), findsOneWidget);
    expect(find.textContaining('fingerprint or face'), findsOneWidget);
    expect(find.textContaining('backup'), findsOneWidget);
  });

  testWidgets('a PIN needs four digits, typed out of sight', (tester) async {
    await show(tester);
    await tap(tester, 'App lock');
    for (final label in ['New PIN, 4 digits', 'New PIN again']) {
      expect(tester.widget<EditableText>(field(label)).obscureText, isTrue);
      await tester.enterText(field(label), '12a');
    }
    await tap(tester, 'Set PIN');
    expect(find.text('A PIN has 4 digits.'), findsOneWidget);
    expect(lock.hasPin, isFalse);
  });

  testWidgets('closing the dialog leaves the lock off', (tester) async {
    await show(tester);
    await tap(tester, 'App lock');
    await tap(tester, 'Cancel');
    expect(tester.widget<CheckRow>(find.byType(CheckRow).first).value, isFalse);
  });

  testWidgets('scope and delay are kept', (tester) async {
    await system.setPin('1234');
    await show(tester);
    await lock.unlockWithPin('1234');
    await tester.pumpAndSettle();
    await tap(tester, 'Diary only');
    await tap(tester, 'After 5 min');
    expect(find.text('Lock the diary now'), findsOneWidget);
    final next = system.newLock();
    addTearDown(next.dispose);
    await next.load();
    expect(next.scope, LockScope.diary);
    expect(next.relockDelay, RelockDelay.fiveMinutes);
  });

  testWidgets('changing the PIN needs the current one', (tester) async {
    await system.setPin('1234');
    await show(tester);
    await lock.unlockWithPin('1234');
    await tester.pumpAndSettle();
    await tap(tester, 'Change PIN');
    await tester.enterText(field('New PIN, 4 digits'), '5678');
    await tester.enterText(field('New PIN again'), '5678');
    await tap(tester, 'Change PIN');
    expect(find.text('Enter your current PIN.'), findsOneWidget);
    await tester.enterText(field('Current PIN'), '0000');
    await tap(tester, 'Change PIN');
    expect(find.text('Wrong PIN.'), findsOneWidget);
    await tester.enterText(field('Current PIN'), '1234');
    await tap(tester, 'Change PIN');
    expect(find.text('Current PIN'), findsNothing);
    expect(await opensWith('5678'), isTrue);
  });

  testWidgets('five wrong PINs make the dialog wait', (tester) async {
    await system.setPin('1234');
    await show(tester);
    await lock.unlockWithPin('1234');
    await tester.pumpAndSettle();
    await tap(tester, 'App lock');
    for (var i = 0; i < 5; i++) {
      await tester.enterText(field('Current PIN'), '0000');
      await tap(tester, 'Turn off');
    }
    expect(find.text('Try again in 0:30'), findsOneWidget);
    expect(
      tester.widget<Btn>(find.widgetWithText(Btn, 'Turn off')).onPressed,
      isNull,
    );
    clock.advance(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Try again in'), findsNothing);
    await tester.enterText(field('Current PIN'), '1234');
    await tap(tester, 'Turn off');
    expect(lock.hasPin, isFalse);
    expect(system.store.values, isEmpty);
  });

  testWidgets('biometrics can stand in for the current PIN', (tester) async {
    system.biometrics.result = BiometricResult.success;
    await system.setPin('1234');
    await show(tester);
    await lock.unlockWithPin('1234');
    await tester.pumpAndSettle();
    expect(find.text('Fingerprint, face or PIN'), findsOneWidget);
    await tap(tester, 'App lock');
    await tap(tester, 'Turn off');
    expect(system.biometrics.prompts, 1);
    expect(lock.hasPin, isFalse);
  });

  testWidgets('while the diary is locked, the lock cannot be weakened', (
    tester,
  ) async {
    await system.setPin('1234', scope: LockScope.diary);
    await show(tester);
    await tap(tester, 'After 5 min');
    expect(find.text('Unlock the diary first'), findsOneWidget);
    await tap(tester, 'Close');
    expect(lock.relockDelay, RelockDelay.none);
    await tap(tester, 'After 5 min');
    for (final digit in ['1', '2', '3', '4']) {
      await tap(tester, digit);
    }
    expect(find.text('Unlock the diary first'), findsNothing);
    expect(lock.relockDelay, RelockDelay.fiveMinutes);
    await tap(tester, 'Lock the diary now');
    expect(lock.locksDiary, isTrue);
  });

  testWidgets('a failed save is told', (tester) async {
    await show(tester);
    system.store.problem = 'The keyring is not available.';
    await tap(tester, 'App lock');
    await tester.enterText(field('New PIN, 4 digits'), '1234');
    await tester.enterText(field('New PIN again'), '1234');
    await tap(tester, 'Set PIN');
    expect(find.textContaining('The PIN was not saved.'), findsOneWidget);
  });

  testWidgets('diary previews are a setting', (tester) async {
    await show(tester);
    await tap(tester, 'Show diary text in previews');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PrivacySection)),
    );
    expect(container.read(settingsProvider).diaryPreviews, isTrue);
  });

  testWidgets('fits everywhere', (tester) async {
    system.store.problem = 'The system keyring is not available.';
    system.store.values['app_lock'] = 'x';
    // The check has no overrides, so they are put below its scope.
    lock = system.newLock();
    await lock.load();
    await expectNoOverflowEverywhere(
      tester,
      (_) => UncontrolledProviderScope(
        container: ProviderContainer(
          overrides: [
            storeProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
            ...system.overrides(lock: lock),
          ],
        ),
        child: const SingleChildScrollView(child: PrivacySection()),
      ),
    );
  });
}
