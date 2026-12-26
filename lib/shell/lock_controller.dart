import 'dart:convert';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../platform/biometrics.dart';
import '../platform/secure_store.dart';

/// What the lock covers.
enum LockScope { app, diary }

/// How long the app may stay in the background before it locks again.
enum RelockDelay {
  none(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const RelockDelay(this.duration);

  final Duration duration;
}

enum LockFailure {
  /// Not four digits. Not counted as an attempt.
  invalidPin,
  wrongPin,

  /// See [LockResult.retryAfter].
  tooManyAttempts,

  /// The current PIN is needed, because biometrics are not available.
  proofNeeded,
  biometricsFailed,

  /// The user closed the biometric prompt. Nothing needs to be shown.
  cancelled,

  /// A PIN is set but cannot be read. See [LockController.problem].
  pinUnreadable,

  /// The secure store refused a change, so nothing was changed.
  storeUnavailable,

  /// The app was locked again before the check ended.
  interrupted,

  /// Unlock first.
  locked,
}

class LockResult {
  const LockResult.ok() : failure = null, message = '', retryAfter = null;

  const LockResult.failed(
    LockFailure this.failure,
    this.message, [
    this.retryAfter,
  ]);

  final LockFailure? failure;

  /// Why it failed, ready to show. Empty on success.
  final String message;

  /// How long to wait before the next PIN, when there is a delay.
  final Duration? retryAfter;

  bool get ok => failure == null;
}

/// Turns a PIN into the 32 bytes that are stored.
typedef PinHash = Future<Uint8List> Function(
  String pin,
  Uint8List salt,
  int iterations,
);

/// Locks the app, or only the diary, behind a 4-digit PIN or biometrics.
///
/// This keeps other people who pick up the device out of the app. It does
/// **not** encrypt the database: someone who can read the app's files can read
/// everything in them, and 10,000 possible PINs can be tried quickly by anyone
/// who gets hold of the stored hash.
///
/// The lock is off until a PIN is set, and always closed after a start.
/// Whatever goes wrong while reading or checking leaves it closed.
class LockController extends ChangeNotifier {
  LockController({
    required this._store,
    required this._biometrics,
    required this._clock,
    Duration Function()? uptime,
    this._hash = _hashInBackground,
  }) : _uptime = uptime ?? _stopwatch();

  static const _key = 'app_lock';

  /// About 50 ms on a 2024 laptop, so roughly 200 ms on a phone. The count is
  /// stored with each hash, so it can be raised later.
  static const _iterations = 10000;

  final SecureStore _store;
  final Biometrics _biometrics;
  final Clock _clock;

  /// Time that only moves forward, whatever happens to the wall clock. It may
  /// stand still while the device sleeps, so both are used.
  final Duration Function() _uptime;
  final PinHash _hash;

  _SavedPin? _pin;
  String? _problem;
  bool _loaded = false;
  bool _locked = true;
  bool _disposed = false;
  LockScope _scope = LockScope.app;
  RelockDelay _relockDelay = RelockDelay.none;

  /// The running delay after wrong PINs.
  Duration _wait = Duration.zero;
  late _Moment _waitStart = _now();

  _Moment? _leftAt;

  /// Changes on every lock, so an older unlock cannot undo a newer lock.
  int _lockCount = 0;
  Future<void> _queue = Future.value();

  /// False until [load] has finished. The app counts as locked until then.
  bool get loaded => _loaded;

  bool get hasPin => _pin != null || _problem != null;

  /// Why the saved PIN cannot be read, or null when all is well.
  String? get problem => _problem;

  bool get isLocked => _locked;

  /// Whether every page must be hidden.
  bool get locksApp => _locked && _scope == LockScope.app;

  /// Whether the diary page, block and search results must be hidden.
  bool get locksDiary => _locked;

  LockScope get scope => _scope;

  RelockDelay get relockDelay => _relockDelay;

  /// Time left before another PIN is accepted. Zero when one can be tried.
  Duration get retryAfter {
    final left = _wait - _since(_waitStart);
    return left.isNegative ? Duration.zero : left;
  }

  /// Reads the saved PIN. Call once at the start, and again to retry when
  /// there is a [problem].
  Future<void> load() => _inTurn(_load);

  /// Locks now, if a PIN is set.
  void lockNow() {
    if (!hasPin) return;
    _lockCount++;
    if (_locked) return;
    _locked = true;
    _tell();
  }

  /// Call when the app is no longer visible (hidden or paused), not when it
  /// only loses focus: a biometric prompt does that too.
  void didEnterBackground() {
    _leftAt ??= _now();
    if (_relockDelay == RelockDelay.none) lockNow();
  }

  /// Call when the app is visible again, before it draws.
  void didReturn() {
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null) return;
    if (_since(leftAt) >= _relockDelay.duration || _clockWentBack(leftAt)) {
      lockNow();
    }
  }

  Future<LockResult> unlockWithPin(String pin) {
    if (!_isPin(pin)) return Future.value(_invalidPin);
    final lockCount = _lockCount;
    return _inTurn(() async {
      await _load();
      if (!hasPin) return const LockResult.ok();
      final checked = await _check(pin);
      return checked.ok ? _unlock(lockCount) : checked;
    });
  }

  /// Also works while there is a [problem], as it proves who is there without
  /// the saved PIN.
  Future<LockResult> unlockWithBiometrics() async {
    final lockCount = _lockCount;
    await load();
    if (!hasPin) return const LockResult.ok();
    final asked = await _askBiometrics('Unlock borrd');
    if (!asked.ok) return asked;
    return _inTurn(() async {
      await _forgetAttempts();
      return _unlock(lockCount);
    });
  }

  /// Sets, changes or, with null, removes the PIN.
  ///
  /// When one is already set, this needs [currentPin], or asks for biometrics
  /// if that is null. A wrong [currentPin] counts as a failed attempt.
  Future<LockResult> setPin(String? pin, {String? currentPin}) async {
    if (pin != null && !_isPin(pin)) return _invalidPin;
    if (currentPin != null && !_isPin(currentPin)) return _invalidPin;
    await load();
    var proven = false;
    if (hasPin && currentPin == null) {
      final asked = await _askBiometrics(
        pin == null ? 'Remove the borrd PIN' : 'Change the borrd PIN',
      );
      if (!asked.ok) return asked;
      proven = true;
    }
    return _inTurn(() async {
      if (hasPin && !proven) {
        if (currentPin == null) return _proofNeeded;
        final checked = await _check(currentPin);
        if (!checked.ok) return checked;
      }
      return pin == null ? _removePin() : _savePin(pin);
    });
  }

  /// Without a PIN the choice is kept in memory and saved with the next one.
  Future<LockResult> setScope(LockScope scope) => _saveSettings(scope: scope);

  /// Without a PIN the choice is kept in memory and saved with the next one.
  Future<LockResult> setRelockDelay(RelockDelay delay) =>
      _saveSettings(relockDelay: delay);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load() async {
    if (_loaded && _problem == null) return;
    try {
      final text = await _store.read(_key);
      _pin = text == null ? null : _SavedPin.parse(text);
      _problem = null;
    } on SecureStoreException catch (error) {
      _problem = '${error.message} Your PIN cannot be checked.';
    } catch (_) {
      _problem = 'The saved PIN is damaged and cannot be checked.';
    }
    final pin = _pin;
    if (pin != null && _problem == null) {
      _scope = pin.scope;
      _relockDelay = pin.relockDelay;
      // The clock may have been set back since the last wrong PIN. Then the
      // whole delay starts again instead of lasting until that date.
      final passed = _clock.now().difference(pin.lastFailure);
      _startWait(
        _delayAfter(pin.failures) -
            (passed.isNegative ? Duration.zero : passed),
      );
    }
    if (!hasPin) _locked = false;
    _loaded = true;
    _tell();
  }

  /// Checks [pin] against the saved one and counts the attempt.
  Future<LockResult> _check(String pin) async {
    final saved = _pin;
    if (saved == null || _problem != null) return _unreadable;
    if (retryAfter > Duration.zero) {
      return LockResult.failed(
        LockFailure.tooManyAttempts,
        'Too many wrong PINs. Wait before you try again.',
        retryAfter,
      );
    }
    // Counted before the check, so closing the app during it is no free try.
    final counted = saved.withAttempt(saved.failures + 1, _clock.now());
    final refused = await _write(counted, 'The PIN was not checked.');
    if (refused != null) return refused;
    _pin = counted;
    _startWait(_delayAfter(counted.failures));
    if (sameBytes(await _hash(pin, saved.salt, saved.iterations), saved.hash)) {
      await _forgetAttempts();
      return const LockResult.ok();
    }
    _tell();
    return LockResult.failed(
      LockFailure.wrongPin,
      'Wrong PIN.',
      retryAfter > Duration.zero ? retryAfter : null,
    );
  }

  Future<void> _forgetAttempts() async {
    _startWait(Duration.zero);
    final pin = _pin;
    if (pin == null || _problem != null || pin.failures == 0) return;
    final cleared = pin.withAttempt(0, pin.lastFailure);
    _pin = cleared;
    // The user proved who they are. If this is not saved, the old count comes
    // back after a restart, which only makes the lock stricter.
    await _write(cleared, '');
  }

  LockResult _unlock(int lockCount) {
    if (lockCount != _lockCount) {
      return const LockResult.failed(
        LockFailure.interrupted,
        'borrd was locked again. Try once more.',
      );
    }
    if (_locked) {
      _locked = false;
      _tell();
    }
    return const LockResult.ok();
  }

  Future<LockResult> _askBiometrics(String reason) async =>
      switch (await _biometrics.authenticate(reason)) {
        BiometricResult.success => const LockResult.ok(),
        BiometricResult.cancelled => const LockResult.failed(
          LockFailure.cancelled,
          'Cancelled.',
        ),
        BiometricResult.failed => const LockResult.failed(
          LockFailure.biometricsFailed,
          'Not recognised. Try again or use your PIN.',
        ),
        BiometricResult.lockedOut => const LockResult.failed(
          LockFailure.biometricsFailed,
          'Too many tries. Use your PIN.',
        ),
        BiometricResult.unavailable => _proofNeeded,
      };

  Future<LockResult> _savePin(String pin) async {
    final random = Random.secure();
    final salt = Uint8List.fromList(
      List.generate(16, (_) => random.nextInt(256)),
    );
    final saved = _SavedPin(
      salt: salt,
      iterations: _iterations,
      hash: await _hash(pin, salt, _iterations),
      scope: _scope,
      relockDelay: _relockDelay,
      failures: 0,
      lastFailure: _clock.now(),
    );
    final refused = await _write(saved, 'The PIN was not saved.');
    if (refused != null) return refused;
    _pin = saved;
    _problem = null;
    _startWait(Duration.zero);
    _tell();
    return const LockResult.ok();
  }

  Future<LockResult> _removePin() async {
    if (!hasPin) return const LockResult.ok();
    final refused = await _write(null, 'The PIN was not removed.');
    if (refused != null) return refused;
    _pin = null;
    _problem = null;
    _locked = false;
    _startWait(Duration.zero);
    _tell();
    return const LockResult.ok();
  }

  Future<LockResult> _saveSettings({
    LockScope? scope,
    RelockDelay? relockDelay,
  }) => _inTurn(() async {
    await _load();
    if (_locked) {
      return const LockResult.failed(LockFailure.locked, 'Unlock borrd first.');
    }
    if (_problem != null) return _unreadable;
    if (_pin case final pin?) {
      final changed = pin.withSettings(
        scope ?? _scope,
        relockDelay ?? _relockDelay,
      );
      final refused = await _write(changed, 'The setting was not saved.');
      if (refused != null) return refused;
      _pin = changed;
    }
    _scope = scope ?? _scope;
    _relockDelay = relockDelay ?? _relockDelay;
    _tell();
    return const LockResult.ok();
  });

  /// Null when the change was stored, otherwise the reason it was not.
  Future<LockResult?> _write(_SavedPin? pin, String consequence) async {
    try {
      await _store.write(_key, pin?.toText());
      return null;
    } on SecureStoreException catch (error) {
      return LockResult.failed(
        LockFailure.storeUnavailable,
        '${error.message} $consequence',
      );
    }
  }

  /// Runs [job] after the ones before it, so two attempts at once are counted
  /// one after the other.
  Future<T> _inTurn<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  LockResult get _unreadable =>
      LockResult.failed(LockFailure.pinUnreadable, _problem ?? '');

  void _startWait(Duration wait) {
    _wait = wait;
    _waitStart = _now();
  }

  _Moment _now() => (wall: _clock.now(), uptime: _uptime());

  Duration _since(_Moment start) {
    final wall = _clock.now().difference(start.wall);
    final up = _uptime() - start.uptime;
    return wall > up ? wall : up;
  }

  /// Whether the wall clock ran behind the uptime, which only happens when it
  /// was set back. A second is left for small automatic corrections.
  bool _clockWentBack(_Moment start) =>
      _clock.now().difference(start.wall) + const Duration(seconds: 1) <
      _uptime() - start.uptime;

  void _tell() {
    if (!_disposed) notifyListeners();
  }
}

typedef _Moment = ({DateTime wall, Duration uptime});

Duration Function() _stopwatch() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

const _invalidPin = LockResult.failed(
  LockFailure.invalidPin,
  'A PIN has 4 digits.',
);

const _proofNeeded = LockResult.failed(
  LockFailure.proofNeeded,
  'Enter your current PIN.',
);

final _fourDigits = RegExp(r'^[0-9]{4}$');

bool _isPin(String text) => _fourDigits.hasMatch(text);

/// Four wrong PINs are free. From the fifth on, each one makes the wait longer.
Duration _delayAfter(int failures) => switch (failures) {
  < 5 => Duration.zero,
  5 => const Duration(seconds: 30),
  6 => const Duration(minutes: 1),
  7 => const Duration(minutes: 5),
  8 => const Duration(minutes: 15),
  _ => const Duration(hours: 1),
};

/// What the secure store holds.
class _SavedPin {
  _SavedPin({
    required this.salt,
    required this.iterations,
    required this.hash,
    required this.scope,
    required this.relockDelay,
    required this.failures,
    required this.lastFailure,
  });

  /// Throws on anything that is not a complete, sensible record.
  factory _SavedPin.parse(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    final pin = _SavedPin(
      salt: base64Decode(json['salt']! as String),
      iterations: json['iterations']! as int,
      hash: base64Decode(json['hash']! as String),
      scope: LockScope.values.byName(json['scope']! as String),
      relockDelay: RelockDelay.values.byName(json['relock']! as String),
      failures: json['failures']! as int,
      lastFailure: DateTime.fromMillisecondsSinceEpoch(
        json['lastFailure']! as int,
        isUtc: true,
      ),
    );
    if (pin.salt.length < 16 ||
        pin.hash.length != 32 ||
        pin.iterations < 1 ||
        pin.iterations > 10000000 ||
        pin.failures < 0) {
      throw const FormatException('damaged PIN record');
    }
    return pin;
  }

  final Uint8List salt;
  final int iterations;
  final Uint8List hash;
  final LockScope scope;
  final RelockDelay relockDelay;

  /// Wrong PINs in a row.
  final int failures;
  final DateTime lastFailure;

  _SavedPin withAttempt(int failures, DateTime at) =>
      _copy(failures: failures, lastFailure: at);

  _SavedPin withSettings(LockScope scope, RelockDelay relockDelay) =>
      _copy(scope: scope, relockDelay: relockDelay);

  _SavedPin _copy({
    LockScope? scope,
    RelockDelay? relockDelay,
    int? failures,
    DateTime? lastFailure,
  }) => _SavedPin(
    salt: salt,
    iterations: iterations,
    hash: hash,
    scope: scope ?? this.scope,
    relockDelay: relockDelay ?? this.relockDelay,
    failures: failures ?? this.failures,
    lastFailure: lastFailure ?? this.lastFailure,
  );

  String toText() => jsonEncode({
    'salt': base64Encode(salt),
    'iterations': iterations,
    'hash': base64Encode(hash),
    'scope': scope.name,
    'relock': relockDelay.name,
    'failures': failures,
    'lastFailure': lastFailure.millisecondsSinceEpoch,
  });
}

Future<Uint8List> _hashInBackground(
  String pin,
  Uint8List salt,
  int iterations,
) => compute((job) => pbkdf2(utf8.encode(job.$1), job.$2, job.$3, 32), (
  pin,
  salt,
  iterations,
));

/// PBKDF2-HMAC-SHA256 as in RFC 8018. Slow on purpose: call it in an isolate.
@visibleForTesting
Uint8List pbkdf2(
  List<int> password,
  List<int> salt,
  int iterations,
  int length,
) {
  final mac = Hmac(sha256, password);
  final output = BytesBuilder();
  for (var index = 1; output.length < length; index++) {
    final number = ByteData(4)..setUint32(0, index);
    var round = mac.convert([...salt, ...number.buffer.asUint8List()]).bytes;
    final block = Uint8List.fromList(round);
    for (var i = 1; i < iterations; i++) {
      round = mac.convert(round).bytes;
      for (var j = 0; j < block.length; j++) {
        block[j] ^= round[j];
      }
    }
    output.add(block);
  }
  return Uint8List.sublistView(output.takeBytes(), 0, length);
}

/// Compares without stopping at the first difference, so the time taken says
/// nothing about how much was right.
@visibleForTesting
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}
