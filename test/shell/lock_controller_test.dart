import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:borrd/core/clock.dart';
import 'package:borrd/platform/biometrics.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:borrd/shell/pin_record.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fast stand-in for the real hash, which has its own tests.
Future<Uint8List> _quickHash(
  String pin,
  Uint8List salt,
  int iterations,
) async =>
    Uint8List.fromList(sha256.convert([...salt, ...utf8.encode(pin)]).bytes);

/// A biometric prompt that stays open until the test answers it.
class _OpenPrompt implements Biometrics {
  int prompts = 0;
  late Completer<BiometricResult> _answer;

  @override
  Future<bool> available() async => true;

  @override
  Future<BiometricResult> authenticate(String reason) {
    prompts++;
    return (_answer = Completer()).future;
  }

  void answer(BiometricResult result) => _answer.complete(result);
}

/// Fails with something that is not a [SecureStoreException].
class _BrokenStore extends FakeSecureStore {
  bool broken = false;

  @override
  Future<void> write(String key, String? value) async {
    if (broken) throw StateError('broken');
    return super.write(key, value);
  }
}

/// Holds back writes until [hold] completes.
class _SlowWrites extends FakeSecureStore {
  Completer<void>? hold;

  @override
  Future<void> write(String key, String? value) async {
    await hold?.future;
    return super.write(key, value);
  }
}

void main() {
  late FakeSecureStore store;
  late FakeBiometrics biometrics;
  late FakeClock clock;
  late Duration uptime;
  late LockController lock;

  LockController build({PinHash hash = _quickHash}) => LockController(
    store: store,
    biometrics: biometrics,
    clock: clock,
    uptime: () => uptime,
    hash: hash,
  );

  /// Lets real time pass: both the wall clock and the uptime move.
  void pass(Duration time) {
    clock.advance(time);
    uptime += time;
  }

  Future<void> restart() async {
    lock = build();
    await lock.load();
  }

  Future<void> wrong(int times) async {
    for (var i = 0; i < times; i++) {
      pass(lock.retryAfter);
      expect((await lock.unlockWithPin('0000')).failure, LockFailure.wrongPin);
    }
  }

  setUp(() async {
    store = FakeSecureStore();
    biometrics = FakeBiometrics();
    clock = FakeClock(DateTime.utc(2026, 12, 26, 12));
    uptime = Duration.zero;
    await restart();
  });

  group('the default hash', () {
    test('the real hash works through the controller', () async {
      lock = LockController(store: store, biometrics: biometrics, clock: clock);
      await lock.setPin('1234');
      final saved =
          jsonDecode(store.values.values.single) as Map<String, Object?>;
      expect(
        base64Decode(saved['hash']! as String),
        pbkdf2(
          utf8.encode('1234'),
          base64Decode(saved['salt']! as String),
          saved['iterations']! as int,
          32,
        ),
      );
      lock.lockNow();
      expect((await lock.unlockWithPin('4321')).ok, isFalse);
      expect((await lock.unlockWithPin('1234')).ok, isTrue);
    });
  });

  group('setting a PIN', () {
    test('the lock is off until a PIN is set', () async {
      expect(lock.hasPin, isFalse);
      expect(lock.isLocked, isFalse);
      lock.lockNow();
      lock.didEnterBackground();
      lock.didReturn();
      expect(lock.isLocked, isFalse);
      expect((await lock.setPin('1234')).ok, isTrue);
      expect(lock.hasPin, isTrue);
      expect(lock.isLocked, isFalse);
    });

    test('is locked until the store has been read', () async {
      final fresh = build();
      expect(fresh.isLocked, isTrue);
      expect(fresh.loaded, isFalse);
      await fresh.load();
      expect(fresh.isLocked, isFalse);
      expect(fresh.loaded, isTrue);
    });

    test('takes exactly four digits', () async {
      for (final bad in ['', '123', '12345', '12a4', '١٢٣٤', '1234\n']) {
        expect((await lock.setPin(bad)).failure, LockFailure.invalidPin);
      }
      expect(lock.hasPin, isFalse);
    });

    test('stores a salted hash and never the PIN', () async {
      await lock.setPin('8642');
      final first = store.values.values.single;
      expect(first, isNot(contains('8642')));
      final saved = jsonDecode(first) as Map<String, Object?>;
      expect(base64Decode(saved['salt']! as String), hasLength(16));
      expect(saved['iterations'], greaterThanOrEqualTo(10000));
      await lock.setPin('8642', currentPin: '8642');
      final second =
          jsonDecode(store.values.values.single) as Map<String, Object?>;
      expect(second['salt'], isNot(saved['salt']));
      expect(second['hash'], isNot(saved['hash']));
    });

    test('is refused with a reason when the store is unavailable', () async {
      store.problem = 'The system keyring is not available.';
      final result = await lock.setPin('1234');
      expect(result.failure, LockFailure.storeUnavailable);
      expect(result.message, contains('The system keyring is not available.'));
      expect(lock.hasPin, isFalse);
      expect(lock.isLocked, isFalse);
      await restart();
      expect(lock.isLocked, isFalse, reason: 'no PIN was ever stored');
    });
  });

  group('changing and removing the PIN', () {
    setUp(() => lock.setPin('1234'));

    test('needs the current PIN when there are no biometrics', () async {
      expect((await lock.setPin('5678')).failure, LockFailure.proofNeeded);
      expect((await lock.setPin(null)).failure, LockFailure.proofNeeded);
      expect(
        (await lock.setPin(null, currentPin: '0000')).failure,
        LockFailure.wrongPin,
      );
      expect((await lock.setPin('5678', currentPin: '1234')).ok, isTrue);
      lock.lockNow();
      expect((await lock.unlockWithPin('1234')).ok, isFalse);
      expect((await lock.unlockWithPin('5678')).ok, isTrue);
      expect((await lock.setPin(null, currentPin: '5678')).ok, isTrue);
      expect(lock.hasPin, isFalse);
      expect(store.values, isEmpty);
    });

    test('works with biometrics and stops when they are cancelled', () async {
      biometrics.result = BiometricResult.cancelled;
      expect((await lock.setPin(null)).failure, LockFailure.cancelled);
      expect(lock.hasPin, isTrue);
      biometrics.result = BiometricResult.success;
      expect((await lock.setPin(null)).ok, isTrue);
      expect(lock.hasPin, isFalse);
    });

    test('wrong current PINs count towards the delay', () async {
      for (var i = 0; i < 5; i++) {
        await lock.setPin(null, currentPin: '0000');
      }
      expect(
        (await lock.setPin(null, currentPin: '1234')).failure,
        LockFailure.tooManyAttempts,
      );
    });

    test('a failed removal keeps the lock', () async {
      biometrics.result = BiometricResult.success;
      store.problem = 'No keyring.';
      final result = await lock.setPin(null);
      expect(result.failure, LockFailure.storeUnavailable);
      expect(lock.hasPin, isTrue);
      lock.lockNow();
      expect(lock.isLocked, isTrue);
    });

    test('a second first PIN cannot slip in without proof', () async {
      await lock.setPin(null, currentPin: '1234');
      final results = await Future.wait([
        lock.setPin('1111'),
        lock.setPin('2222'),
      ]);
      expect(
        results.map((r) => r.failure),
        unorderedEquals([null, LockFailure.proofNeeded]),
      );
    });
  });

  group('wrong PINs', () {
    setUp(() async {
      await lock.setPin('1234');
      lock.lockNow();
    });

    test('the fifth starts a delay that grows', () async {
      await wrong(4);
      expect(lock.retryAfter, Duration.zero);
      final delays = <Duration>[];
      for (var i = 0; i < 7; i++) {
        await wrong(1);
        delays.add(lock.retryAfter);
      }
      expect(delays.map((d) => d.inSeconds), [
        30, 60, 300, 900, 3600, 3600, 3600, //
      ]);
    });

    test('the right PIN is refused during the delay and works after', () async {
      await wrong(5);
      final refused = await lock.unlockWithPin('1234');
      expect(refused.failure, LockFailure.tooManyAttempts);
      expect(refused.retryAfter, const Duration(seconds: 30));
      expect(lock.isLocked, isTrue);
      pass(const Duration(seconds: 30));
      expect((await lock.unlockWithPin('1234')).ok, isTrue);
      lock.lockNow();
      await wrong(4);
      expect(lock.retryAfter, Duration.zero, reason: 'success starts over');
    });

    test('attempts and the delay survive a restart', () async {
      await wrong(3);
      await restart();
      await wrong(2);
      pass(const Duration(seconds: 10));
      await restart();
      expect(lock.isLocked, isTrue);
      expect(lock.retryAfter, const Duration(seconds: 20));
    });

    test('closing the app during a check does not give a free try', () async {
      await wrong(4);
      final never = Completer<Uint8List>();
      lock = build(hash: (_, _, _) => never.future);
      await lock.load();
      unawaited(lock.unlockWithPin('0000'));
      await pumpEventQueue();
      await restart();
      expect(lock.retryAfter, const Duration(seconds: 30));
    });

    test('a clock set back neither ends nor extends the delay', () async {
      await wrong(5);
      clock.advance(const Duration(days: -400));
      expect(lock.retryAfter, const Duration(seconds: 30));
      await restart();
      expect(lock.retryAfter, const Duration(seconds: 30));
      pass(const Duration(seconds: 30));
      expect((await lock.unlockWithPin('1234')).ok, isTrue);
    });

    test('two tries at once are counted one after the other', () async {
      await wrong(4);
      final results = await Future.wait([
        lock.unlockWithPin('0000'),
        lock.unlockWithPin('1234'),
      ]);
      expect(results.map((r) => r.failure), [
        LockFailure.wrongPin,
        LockFailure.tooManyAttempts,
      ]);
    });

    test('a malformed PIN is not counted', () async {
      await wrong(4);
      expect((await lock.unlockWithPin('12')).failure, LockFailure.invalidPin);
      expect(lock.retryAfter, Duration.zero);
    });

    test('no check happens when the attempt cannot be recorded', () async {
      store.problem = 'No keyring.';
      final result = await lock.unlockWithPin('1234');
      expect(result.failure, LockFailure.storeUnavailable);
      expect(result.message, contains('No keyring.'));
      expect(lock.isLocked, isTrue);
    });
  });

  group('a PIN that cannot be read', () {
    setUp(() async {
      await lock.setPin('1234');
      await lock.setScope(LockScope.diary);
      store.problem = 'The system keyring is not available.';
      await restart();
    });

    test('locks the whole app and says why', () async {
      expect(lock.locksApp, isTrue);
      expect(lock.hasPin, isTrue);
      expect(lock.problem, contains('The system keyring is not available.'));
      final result = await lock.unlockWithPin('1234');
      expect(result.failure, LockFailure.pinUnreadable);
      expect(result.message, lock.problem);
      expect(lock.isLocked, isTrue);
      expect(
        (await lock.setPin(null, currentPin: '1234')).failure,
        LockFailure.pinUnreadable,
      );
    });

    test('is read again on the next try', () async {
      store.problem = null;
      expect((await lock.unlockWithPin('0000')).failure, LockFailure.wrongPin);
      expect(lock.problem, isNull);
      expect(lock.scope, LockScope.diary);
      expect((await lock.unlockWithPin('1234')).ok, isTrue);
    });

    test('damaged data keeps the lock too', () async {
      store.problem = null;
      final key = store.values.keys.single;
      final good = jsonDecode(store.values[key]!) as Map<String, Object?>;
      final damaged = [
        'not json',
        '[]',
        '{}',
        jsonEncode({...good, 'hash': ''}),
        jsonEncode({...good, 'salt': '%%'}),
        jsonEncode({...good, 'iterations': 0}),
        jsonEncode({...good, 'iterations': 1 << 40}),
        jsonEncode({...good, 'failures': -1}),
        jsonEncode({...good, 'scope': 'nothing'}),
      ];
      for (final text in damaged) {
        store.values[key] = text;
        await restart();
        expect(lock.locksApp, isTrue, reason: text);
        expect(lock.problem, isNotNull, reason: text);
        expect((await lock.unlockWithPin('1234')).ok, isFalse, reason: text);
      }
    });

    test('biometrics still open the app', () async {
      biometrics.result = BiometricResult.success;
      expect((await lock.unlockWithBiometrics()).ok, isTrue);
      expect(lock.isLocked, isFalse);
      lock.didEnterBackground();
      expect(lock.isLocked, isTrue);
    });
  });

  group('biometrics', () {
    setUp(() async {
      await lock.setPin('1234');
      lock.lockNow();
    });

    test('only success unlocks', () async {
      for (final result in BiometricResult.values) {
        lock.lockNow();
        biometrics.result = result;
        final answer = await lock.unlockWithBiometrics();
        expect(answer.ok, result == BiometricResult.success);
        expect(lock.isLocked, result != BiometricResult.success);
      }
    });

    test('success clears the wrong attempts', () async {
      await wrong(5);
      biometrics.result = BiometricResult.success;
      await lock.unlockWithBiometrics();
      await restart();
      expect(lock.retryAfter, Duration.zero);
    });
  });

  group('locking again', () {
    setUp(() => lock.setPin('1234'));

    test('right away locks as soon as the app leaves', () async {
      expect(lock.relockDelay, RelockDelay.none);
      lock.didEnterBackground();
      expect(lock.isLocked, isTrue);
    });

    for (final (delay, minutes) in [
      (RelockDelay.oneMinute, 1),
      (RelockDelay.fiveMinutes, 5),
    ]) {
      test('after $minutes minutes', () async {
        await lock.setRelockDelay(delay);
        lock.didEnterBackground();
        pass(Duration(minutes: minutes) - const Duration(seconds: 1));
        lock.didReturn();
        expect(lock.isLocked, isFalse);
        lock.didEnterBackground();
        pass(Duration(minutes: minutes));
        lock.didReturn();
        expect(lock.isLocked, isTrue);
      });
    }

    test('hidden then paused counts from the first', () async {
      await lock.setRelockDelay(RelockDelay.oneMinute);
      lock.didEnterBackground();
      pass(const Duration(seconds: 40));
      lock.didEnterBackground();
      pass(const Duration(seconds: 30));
      lock.didReturn();
      expect(lock.isLocked, isTrue);
    });

    test('a clock set back does not keep the app open', () async {
      await lock.setRelockDelay(RelockDelay.fiveMinutes);
      lock.didEnterBackground();
      uptime += const Duration(minutes: 10);
      clock.advance(const Duration(minutes: 2));
      lock.didReturn();
      expect(lock.isLocked, isTrue, reason: 'the uptime shows 10 minutes');

      await lock.unlockWithPin('1234');
      lock.didEnterBackground();
      clock.advance(const Duration(hours: -1));
      lock.didReturn();
      expect(lock.isLocked, isTrue, reason: 'the clock moved back');
    });

    test('time asleep counts although the uptime stood still', () async {
      await lock.setRelockDelay(RelockDelay.fiveMinutes);
      lock.didEnterBackground();
      clock.advance(const Duration(minutes: 6));
      lock.didReturn();
      expect(lock.isLocked, isTrue);
    });

    test('an unlock that ends after the app left does not open it', () async {
      final slow = Completer<void>();
      lock = build(
        hash: (pin, salt, n) async {
          await slow.future;
          return _quickHash(pin, salt, n);
        },
      );
      await lock.load();
      final pending = lock.unlockWithPin('1234');
      await pumpEventQueue();
      lock.didEnterBackground();
      slow.complete();
      expect((await pending).failure, LockFailure.interrupted);
      expect(lock.isLocked, isTrue);
    });

    test('a restart always locks', () async {
      await restart();
      expect(lock.isLocked, isTrue);
    });
  });

  group('settings', () {
    setUp(() => lock.setPin('1234'));

    test('diary only locks the diary and not the app', () async {
      lock.lockNow();
      expect((lock.locksApp, lock.locksDiary), (true, true));
      await lock.unlockWithPin('1234');
      expect((lock.locksApp, lock.locksDiary), (false, false));
      await lock.setScope(LockScope.diary);
      lock.lockNow();
      expect((lock.locksApp, lock.locksDiary), (false, true));
    });

    test('survive a restart and a new PIN', () async {
      await lock.setScope(LockScope.diary);
      await lock.setRelockDelay(RelockDelay.fiveMinutes);
      await lock.setPin('5678', currentPin: '1234');
      await restart();
      expect(lock.scope, LockScope.diary);
      expect(lock.relockDelay, RelockDelay.fiveMinutes);
    });

    test('cannot be changed while locked', () async {
      await lock.setScope(LockScope.diary);
      lock.lockNow();
      expect(
        (await lock.setRelockDelay(RelockDelay.fiveMinutes)).failure,
        LockFailure.locked,
      );
      expect(lock.relockDelay, RelockDelay.none);
    });

    test('that cannot be saved are not applied', () async {
      store.problem = 'No keyring.';
      expect(
        (await lock.setScope(LockScope.diary)).failure,
        LockFailure.storeUnavailable,
      );
      expect(lock.scope, LockScope.app);
    });

    test('chosen before the PIN are kept with it', () async {
      await lock.setPin(null, currentPin: '1234');
      await lock.setScope(LockScope.diary);
      await lock.setPin('1234');
      await restart();
      expect(lock.scope, LockScope.diary);
    });
  });

  test('listeners hear about locking and unlocking', () async {
    await lock.setPin('1234');
    final seen = <bool>[];
    lock.addListener(() => seen.add(lock.isLocked));
    lock.lockNow();
    await lock.unlockWithPin('1234');
    expect(seen, [true, false]);
  });

  group('a prompt that pauses the app itself', () {
    late _OpenPrompt prompt;

    setUp(() async {
      await lock.setPin('1234');
      prompt = _OpenPrompt();
      lock = LockController(
        store: store,
        biometrics: prompt,
        clock: clock,
        uptime: () => uptime,
        hash: _quickHash,
      );
      await lock.load();
    });

    Future<Future<LockResult>> open() async {
      final result = lock.unlockWithBiometrics();
      await pumpEventQueue();
      expect(prompt.prompts, 1);
      return result;
    }

    test('unlocks when the app returns before the answer', () async {
      final result = await open();
      lock.didEnterBackground();
      pass(const Duration(seconds: 5));
      lock.didReturn();
      prompt.answer(BiometricResult.success);
      expect((await result).ok, isTrue);
      expect(lock.isLocked, isFalse);
    });

    test('unlocks when the answer comes before the app returns', () async {
      final result = await open();
      lock.didEnterBackground();
      lock.didEnterBackground();
      pass(const Duration(minutes: 3));
      prompt.answer(BiometricResult.success);
      expect((await result).ok, isTrue);
      pass(const Duration(seconds: 1));
      lock.didReturn();
      expect(lock.isLocked, isFalse);
      lock.didEnterBackground();
      expect(lock.isLocked, isTrue, reason: 'the next time counts again');
    });

    test('really leaving ends the prompt and stays locked', () async {
      final result = await open();
      lock.didEnterBackground();
      prompt.answer(BiometricResult.cancelled);
      expect((await result).failure, LockFailure.cancelled);
      lock.didReturn();
      expect(lock.isLocked, isTrue);
    });

    test('leaving after the answer locks', () async {
      final result = await open();
      lock.didEnterBackground();
      lock.didReturn();
      prompt.answer(BiometricResult.success);
      await result;
      lock.didEnterBackground();
      expect(lock.isLocked, isTrue);
    });

    test('never coming back after a success locks too', () async {
      final result = await open();
      lock.didEnterBackground();
      prompt.answer(BiometricResult.success);
      await result;
      pass(const Duration(minutes: 1));
      lock.didReturn();
      expect(lock.isLocked, isTrue);
    });

    test('an explicit lock during the prompt wins', () async {
      final result = await open();
      lock.didEnterBackground();
      lock.lockNow();
      lock.didReturn();
      prompt.answer(BiometricResult.success);
      expect((await result).failure, LockFailure.interrupted);
      expect(lock.isLocked, isTrue);
    });

    test('works while the PIN cannot be read', () async {
      store.problem = 'No keyring.';
      lock = LockController(
        store: store,
        biometrics: prompt,
        clock: clock,
        uptime: () => uptime,
      );
      await lock.load();
      final result = await open();
      lock.didEnterBackground();
      prompt.answer(BiometricResult.success);
      expect((await result).ok, isTrue);
      lock.didReturn();
      expect(lock.isLocked, isFalse);
      expect(lock.problem, isNotNull);
    });

    test('hides an open app meanwhile and gives it back', () async {
      await lock.unlockWithPin('1234');
      final result = lock.setPin('5678');
      await pumpEventQueue();
      lock.didEnterBackground();
      expect(lock.isLocked, isTrue);
      prompt.answer(BiometricResult.success);
      expect((await result).ok, isTrue);
      lock.didReturn();
      expect(lock.isLocked, isFalse);
    });

    test('an explicit lock stops a removal', () async {
      await lock.unlockWithPin('1234');
      final result = lock.setPin(null);
      await pumpEventQueue();
      lock.lockNow();
      prompt.answer(BiometricResult.success);
      expect((await result).failure, LockFailure.interrupted);
      expect(lock.hasPin, isTrue);
      expect(lock.isLocked, isTrue);
    });

    test('an unlock prompt cannot approve a removal', () async {
      final unlock = await open();
      final removal = lock.setPin(null);
      await pumpEventQueue();
      prompt.answer(BiometricResult.success);
      expect((await unlock).ok, isTrue);
      await pumpEventQueue();
      expect(lock.hasPin, isTrue);
      expect(prompt.prompts, 2, reason: 'the removal asks for itself');
      prompt.answer(BiometricResult.cancelled);
      expect((await removal).failure, LockFailure.cancelled);
      expect(lock.hasPin, isTrue);
    });

    test('a second call shares the open prompt', () async {
      final first = await open();
      final second = lock.unlockWithBiometrics();
      await pumpEventQueue();
      expect(prompt.prompts, 1);
      prompt.answer(BiometricResult.success);
      expect((await first).ok, isTrue);
      expect((await second).ok, isTrue);
      lock.lockNow();
      unawaited(lock.unlockWithBiometrics());
      await pumpEventQueue();
      expect(prompt.prompts, 2);
    });
  });

  group('without the window focus', () {
    setUp(() => lock.setPin('1234'));

    for (final (delay, minutes) in [
      (RelockDelay.none, 1),
      (RelockDelay.oneMinute, 1),
      (RelockDelay.fiveMinutes, 5),
    ]) {
      test('${delay.name} locks after $minutes min, still visible', () async {
        await lock.setRelockDelay(delay);
        lock.didLoseFocus();
        expect(lock.focusTimeLeft, Duration(minutes: minutes));
        pass(Duration(minutes: minutes) - const Duration(seconds: 1));
        lock.checkFocus();
        expect(lock.isLocked, isFalse);
        expect(lock.focusTimeLeft, const Duration(seconds: 1));
        pass(const Duration(seconds: 1));
        lock.checkFocus();
        expect(lock.isLocked, isTrue);
      });
    }

    test('coming back in time starts the count again', () async {
      lock.didLoseFocus();
      pass(const Duration(seconds: 50));
      lock.didGainFocus();
      expect(lock.focusTimeLeft, isNull);
      lock.didLoseFocus();
      pass(const Duration(seconds: 50));
      lock.didGainFocus();
      expect(lock.isLocked, isFalse);
    });

    test('coming back late locks, also when no check came between', () async {
      lock.didLoseFocus();
      pass(const Duration(minutes: 2));
      lock.didGainFocus();
      expect(lock.isLocked, isTrue);
    });

    test('losing it twice counts from the first', () async {
      lock.didLoseFocus();
      pass(const Duration(seconds: 40));
      lock.didLoseFocus();
      pass(const Duration(seconds: 20));
      lock.checkFocus();
      expect(lock.isLocked, isTrue);
    });

    test('time without focus counts before the app is hidden', () async {
      await lock.setRelockDelay(RelockDelay.fiveMinutes);
      lock.didLoseFocus();
      pass(const Duration(minutes: 3));
      lock.didEnterBackground();
      pass(const Duration(minutes: 2));
      lock.didReturn();
      expect(lock.isLocked, isTrue);
    });

    test('a clock set back locks', () async {
      lock.didLoseFocus();
      clock.advance(const Duration(hours: -1));
      uptime += const Duration(seconds: 5);
      lock.checkFocus();
      expect(lock.isLocked, isTrue);
    });

    test('time asleep counts', () async {
      lock.didLoseFocus();
      clock.advance(const Duration(hours: 1));
      lock.checkFocus();
      expect(lock.isLocked, isTrue);
    });

    test('nothing locks without a PIN', () async {
      biometrics.result = BiometricResult.success;
      expect((await lock.setPin(null)).ok, isTrue);
      lock.didLoseFocus();
      expect(lock.focusTimeLeft, isNull);
      pass(const Duration(hours: 1));
      lock.checkFocus();
      lock.didGainFocus();
      expect(lock.isLocked, isFalse);
    });

    test('a slow keyring prompt does not stop the right PIN', () async {
      final slow = _SlowWrites()..values.addAll(store.values);
      lock = LockController(
        store: slow,
        biometrics: biometrics,
        clock: clock,
        uptime: () => uptime,
        hash: _quickHash,
      );
      await lock.load();
      slow.hold = Completer();
      final unlock = lock.unlockWithPin('1234');
      await pumpEventQueue();
      lock.didLoseFocus();
      for (var i = 0; i < 9; i++) {
        pass(const Duration(seconds: 10));
        lock.checkFocus();
      }
      slow.hold!.complete();
      expect((await unlock).ok, isTrue);
      lock.didGainFocus();
      expect(lock.isLocked, isFalse);
    });

    test('a slow prompt that took the focus is no reason to lock', () async {
      final prompt = _OpenPrompt();
      lock = LockController(
        store: store,
        biometrics: prompt,
        clock: clock,
        uptime: () => uptime,
        hash: _quickHash,
      );
      await lock.load();
      await lock.unlockWithPin('1234');
      final change = lock.setPin('5678');
      await pumpEventQueue();
      lock.didLoseFocus();
      pass(const Duration(seconds: 90));
      lock.checkFocus();
      expect(lock.isLocked, isTrue);
      prompt.answer(BiometricResult.success);
      expect((await change).ok, isTrue);
      expect(lock.isLocked, isFalse);
      lock.didGainFocus();
      expect(lock.isLocked, isFalse);
    });
  });

  test('a prompt that waited is skipped once nothing is locked', () async {
    await lock.setPin('1234');
    final prompt = _OpenPrompt();
    final slow = _SlowWrites()..values.addAll(store.values);
    lock = LockController(
      store: slow,
      biometrics: prompt,
      clock: clock,
      uptime: () => uptime,
      hash: _quickHash,
    );
    await lock.load();
    await lock.unlockWithPin('0000');
    final first = lock.unlockWithBiometrics();
    await pumpEventQueue();
    slow.hold = Completer();
    prompt.answer(BiometricResult.success);
    await pumpEventQueue();
    // The first has its yes, but has not opened anything yet.
    expect(lock.isLocked, isTrue);
    final second = lock.unlockWithBiometrics();
    await pumpEventQueue();
    slow.hold!.complete();
    await pumpEventQueue();
    expect(prompt.prompts, 1);
    expect((await first).ok && (await second).ok, isTrue);
    expect((await lock.unlockWithBiometrics()).ok, isTrue);
    expect(prompt.prompts, 1);
  });

  test('an unlock that waited for another prompt asks no more', () async {
    await lock.setPin('1234');
    final prompt = _OpenPrompt();
    lock = LockController(
      store: store,
      biometrics: prompt,
      clock: clock,
      uptime: () => uptime,
      hash: _quickHash,
    );
    await lock.load();
    await lock.unlockWithPin('1234');
    final change = lock.setPin('5678');
    await pumpEventQueue();
    lock.didEnterBackground(); // The prompt hides the app.
    final unlock = lock.unlockWithBiometrics();
    await pumpEventQueue();
    prompt.answer(BiometricResult.success);
    await pumpEventQueue();
    expect(prompt.prompts, 1);
    expect((await change).ok && (await unlock).ok, isTrue);
  });

  test('a damaged record tells which file marks it', () async {
    await lock.setPin('1234');
    store.values[store.values.keys.single] = 'damaged';
    store.mark = '/marks/app_lock.stored';
    await restart();
    expect(lock.isDamaged, isTrue);
    expect(await lock.resetPath(), '/marks/app_lock.stored');
    store.problem = 'The system keyring is not available.';
    await restart();
    expect(lock.isDamaged, isFalse);
  });

  test('a double-tapped wrong PIN counts once', () async {
    await lock.setPin('1234');
    lock.lockNow();
    await wrong(3);
    final results = await Future.wait([
      lock.unlockWithPin('0000'),
      lock.unlockWithPin('0000'),
    ]);
    expect(results.map((r) => r.failure), everyElement(LockFailure.wrongPin));
    expect(lock.retryAfter, Duration.zero, reason: 'four in all');
    await lock.unlockWithPin('0000');
    expect(lock.retryAfter, const Duration(seconds: 30));
  });

  test('an unreadable PIN can be replaced after biometrics', () async {
    await lock.setPin('1234');
    store.values[store.values.keys.single] = 'damaged';
    await restart();
    expect(lock.problem, isNotNull);
    biometrics.result = BiometricResult.success;
    expect((await lock.setPin('5678')).ok, isTrue);
    expect(lock.problem, isNull);
    await restart();
    expect((await lock.unlockWithPin('5678')).ok, isTrue);
  });

  test('deleting the marker is not suggested for a locked keyring', () async {
    await lock.setPin('1234');
    store
      ..mark = '/marks/app_lock.stored'
      ..problem = 'The system keyring is locked. Unlock it and try again.'
      ..temporary = true;
    await restart();
    expect(lock.problem, contains('Unlock it'));
    expect(await lock.resetPath(), isNull);
    store.temporary = false;
    await restart();
    expect(await lock.resetPath(), '/marks/app_lock.stored');
  });

  test('unexpected errors become results and keep the lock', () async {
    final broken = _BrokenStore();
    store = broken;
    await restart();
    broken.broken = true;
    expect((await lock.setPin('1234')).failure, LockFailure.storeUnavailable);
    broken.broken = false;
    lock = build(hash: (_, _, _) => throw StateError('no isolate'));
    expect((await lock.setPin('1234')).failure, LockFailure.checkFailed);
    expect(lock.hasPin, isFalse);
    await restart();
    await lock.setPin('1234');
    lock = build(hash: (_, _, _) async => throw StateError('no isolate'));
    final result = await lock.unlockWithPin('1234');
    expect(result.failure, LockFailure.checkFailed);
    expect(result.message, isNotEmpty);
    expect(lock.isLocked, isTrue);
  });

  group('with the real store', () {
    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final values = <String, String>{};
    PlatformException? error;
    late Directory folder;
    late PluginSecureStore real;

    Future<LockController> start() async {
      final started = LockController(
        store: real,
        biometrics: biometrics,
        clock: clock,
        uptime: () => uptime,
        hash: _quickHash,
      );
      await started.load();
      return started;
    }

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      values.clear();
      error = null;
      folder = await Directory.systemTemp.createTemp('borrd_lock');
      real = PluginSecureStore(folder: () async => folder);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (error case final error?) throw error;
            final args = call.arguments as Map<Object?, Object?>;
            final key = args['key']! as String;
            if (call.method == 'read') return values[key];
            if (call.method == 'delete') values.remove(key);
            if (call.method == 'write') values[key] = args['value']! as String;
            return null;
          });
    });
    tearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await folder.delete(recursive: true);
    });

    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      test('a lost or unreadable PIN locks on ${platform.name}', () async {
        debugDefaultTargetPlatformOverride = platform;
        expect((await (await start()).setPin('1234')).ok, isTrue);
        final saved = Map.of(values);
        values.clear();
        lock = await start();
        expect(lock.locksApp, isTrue);
        expect(lock.problem, contains('lost'));
        final help = await lock.resetPath();
        expect(help, platform == TargetPlatform.linux ? isNotNull : isNull);

        values.addAll(saved);
        error = PlatformException(code: 'broken');
        lock = await start();
        expect(lock.locksApp, isTrue);
        expect(lock.problem, isNotNull);
        error = null;
        expect((await lock.unlockWithPin('1234')).ok, isTrue);
        expect(await lock.resetPath(), isNull, reason: 'nothing to help with');
      });
    }

    test(
      'deleting the marker opens the app when the keyring is gone',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await (await start()).setPin('1234');
        error = PlatformException(code: 'Libsecret error');
        lock = await start();
        await File((await lock.resetPath())!).delete();
        lock = await start();
        expect(lock.isLocked, isFalse);
      },
    );
  });

  test('disposal during an unlock is quiet', () async {
    await lock.setPin('1234');
    final slow = Completer<void>();
    lock = build(
      hash: (pin, salt, n) async {
        await slow.future;
        return _quickHash(pin, salt, n);
      },
    );
    await lock.load();
    var told = 0;
    lock.addListener(() => told++);
    final pending = lock.unlockWithPin('1234');
    await pumpEventQueue();
    lock.dispose();
    slow.complete();
    expect((await pending).ok, isTrue);
    expect(told, 0);
  });

  test('nothing is told after dispose', () async {
    final fresh = build();
    final loading = fresh.load();
    fresh.dispose();
    await loading;
  });
}
