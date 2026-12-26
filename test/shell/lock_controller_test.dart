import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/platform/biometrics.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Fast stand-in for the real hash, which has its own tests.
Future<Uint8List> _quickHash(
  String pin,
  Uint8List salt,
  int iterations,
) async =>
    Uint8List.fromList(sha256.convert([...salt, ...utf8.encode(pin)]).bytes);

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

  group('PBKDF2-HMAC-SHA256', () {
    test('matches RFC 7914 section 11', () {
      expect(
        _hex(pbkdf2(utf8.encode('passwd'), utf8.encode('salt'), 1, 64)),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
        '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783',
      );
      expect(
        _hex(pbkdf2(utf8.encode('Password'), utf8.encode('NaCl'), 80000, 64)),
        '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56'
        'a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d',
      );
    });

    test('cuts the output to the asked length', () {
      expect(
        _hex(pbkdf2(utf8.encode('password'), utf8.encode('salt'), 4096, 32)),
        'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
      );
      expect(pbkdf2(utf8.encode('p'), utf8.encode('s'), 1, 20), hasLength(20));
    });

    test('the comparison needs equal length and content', () {
      expect(sameBytes([1, 2], [1, 2]), isTrue);
      expect(sameBytes([1, 2], [1, 3]), isFalse);
      expect(sameBytes([1, 2], [1, 2, 0]), isFalse);
    });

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

  test('nothing is told after dispose', () async {
    final fresh = build();
    final loading = fresh.load();
    fresh.dispose();
    await loading;
  });
}
