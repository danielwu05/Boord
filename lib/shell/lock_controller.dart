import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../platform/biometrics.dart';
import '../platform/secure_store.dart';
import 'pin_record.dart';

export 'pin_record.dart' show LockScope, PinHash, RelockDelay;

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

  /// The check itself broke. The PIN may be right.
  checkFailed,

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
    this._hash = hashPin,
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

  PinRecord? _pin;
  String? _problem;

  /// Whether the [problem] is a store or value that is gone, and not one that is
  /// only locked or slow, nor a damaged record.
  bool _storeLost = false;

  /// Whether the store works, but what it holds for the PIN is no use.
  bool _damaged = false;
  bool _loaded = false;
  bool _locked = true;
  bool _disposed = false;
  LockScope _scope = LockScope.app;
  RelockDelay _relockDelay = RelockDelay.none;

  /// The running delay after wrong PINs.
  Duration _wait = Duration.zero;
  late _Moment _waitStart = _now();

  /// How long a phone may take to show the app again after a biometric prompt
  /// that hid it.
  static const _promptReturn = Duration(seconds: 10);

  _Moment? _leftAt;

  /// Whether the app went to the background while the prompt was open. That may
  /// be the prompt's own doing, so a success undoes the lock it caused.
  bool _leftDuringPrompt = false;

  /// Whether a prompt succeeded and the app has yet to become visible again.
  bool _returnsFromPrompt = false;

  /// Since when another window has the focus, and whether a prompt was open
  /// then, which may have taken it.
  _Moment? _blurredAt;
  bool _blurredDuringPrompt = false;

  /// The running [unlockWithBiometrics], shared by everyone who asks meanwhile.
  Future<LockResult>? _biometricUnlock;

  /// The open biometric prompt and what it asks for.
  Future<_Proof>? _prompt;
  String? _promptReason;

  /// PIN checks that have not ended, so a double tap counts once.
  final _checks = <Object, Future<LockResult>>{};

  /// Changes on every lock, so an older unlock cannot undo a newer lock.
  int _lockCount = 0;

  /// The same, but without locks that an open prompt may have caused.
  int _firmLockCount = 0;
  Future<void> _queue = Future.value();

  /// False until [load] has finished. The app counts as locked until then.
  bool get loaded => _loaded;

  bool get hasPin => _pin != null || _problem != null;

  /// Why the saved PIN cannot be read, or null when all is well.
  String? get problem => _problem;

  /// Whether the [problem] is the saved PIN itself. To get rid of it, its entry
  /// in the system's keyring has to go before the file at [resetPath], which
  /// would otherwise come back.
  bool get isDamaged => _damaged;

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

  /// The file to delete by hand to get back in after the system keyring was
  /// lost or the saved PIN was damaged, for the help text next to the [problem].
  /// Null when there is no such problem or no such file, and while the keyring
  /// is only locked or slow.
  Future<String?> resetPath() async {
    if (!_storeLost && !_damaged) return null;
    try {
      return await _store.markPath(_key);
    } catch (_) {
      return null;
    }
  }

  /// Locks now, if a PIN is set.
  void lockNow() => _lock(firm: true);

  /// Call when the app is no longer visible, in `AppLifecycleListener.onHide`,
  /// not when it only loses focus.
  void didEnterBackground() {
    if (_returnsFromPrompt) return;
    if (_leftAt == null) {
      _leftAt = _now();
      _leftDuringPrompt = _prompt != null;
    }
    if (_relockDelay == RelockDelay.none) _lock(firm: !_leftDuringPrompt);
  }

  /// Call when the app is visible again, before the first frame: in
  /// `AppLifecycleListener.onShow`, as `resumed` comes too late.
  void didReturn() {
    checkFocus();
    final leftAt = _leftAt;
    final firm = !_leftDuringPrompt;
    var allowed = _relockDelay.duration;
    if (_returnsFromPrompt && allowed < _promptReturn) allowed = _promptReturn;
    _leftAt = null;
    _leftDuringPrompt = false;
    _returnsFromPrompt = false;
    if (leftAt == null) return;
    if (_since(leftAt) >= allowed || _clockWentBack(leftAt)) _lock(firm: firm);
  }

  /// Call on computers when another window gets the focus. The app may stay in
  /// view, and under some window managers it is never hidden, so time without
  /// the focus counts as being away too. Then call [checkFocus] after
  /// [focusTimeLeft].
  void didLoseFocus() {
    if (_blurredAt != null) return;
    _blurredAt = _now();
    _blurredDuringPrompt = _prompt != null;
  }

  /// Call when the app has the focus again.
  void didGainFocus() {
    checkFocus();
    _blurredAt = null;
    _blurredDuringPrompt = false;
  }

  /// Locks if the app was without the focus for too long.
  void checkFocus() {
    final since = _blurredAt;
    // Locking again would stop an unlock that waits for the system's prompt.
    if (since == null || _locked) return;
    if (_since(since) >= _focusDelay || _clockWentBack(since)) {
      _lock(firm: !_blurredDuringPrompt);
    }
  }

  /// When [checkFocus] will lock. Null while the app has the focus or nothing
  /// can be locked.
  Duration? get focusTimeLeft {
    final since = _blurredAt;
    if (since == null || !hasPin || _locked) return null;
    final left = _focusDelay - _since(since);
    return left.isNegative ? Duration.zero : left;
  }

  /// Never right away: file dialogs and the system's own prompts take the focus
  /// as well.
  Duration get _focusDelay => _relockDelay == RelockDelay.none
      ? const Duration(minutes: 1)
      : _relockDelay.duration;

  /// The same PIN sent again while it is being checked is one attempt.
  Future<LockResult> unlockWithPin(String pin) {
    if (!_isPin(pin)) return Future.value(_invalidPin);
    final lockCount = _lockCount;
    return _once((pin, lockCount), () {
      return _inTurn(() async {
        await _load();
        if (!hasPin) return const LockResult.ok();
        final checked = await _check(pin);
        if (!checked.ok) return checked;
        return lockCount == _lockCount ? _unlock() : _interrupted;
      });
    });
  }

  /// Also works while there is a [problem], as it proves who is there without
  /// the saved PIN.
  Future<LockResult> unlockWithBiometrics() =>
      _biometricUnlock ??= _unlockWithBiometrics().whenComplete(() {
        _biometricUnlock = null;
      });

  Future<LockResult> _unlockWithBiometrics() async {
    await load();
    if (_prompt != null) {
      // One that changes the PIN. Its yes may also open the app.
      await Future.wait(_checks.values.toList());
    }
    if (!hasPin || !_locked) return const LockResult.ok();
    final proof = await _askBiometrics('Unlock borrd');
    if (!proof.result.ok) return proof.result;
    return _inTurn(() async {
      await _forgetAttempts();
      return proof.firmLockCount == _firmLockCount ? _unlock() : _interrupted;
    });
  }

  /// Sets, changes or, with null, removes the PIN.
  ///
  /// When one is already set, this needs [currentPin], or asks for biometrics
  /// if that is null. A wrong [currentPin] counts as a failed attempt.
  Future<LockResult> setPin(String? pin, {String? currentPin}) {
    if (pin != null && !_isPin(pin)) return Future.value(_invalidPin);
    if (currentPin != null && !_isPin(currentPin)) {
      return Future.value(_invalidPin);
    }
    return _once((pin, currentPin, _lockCount), () async {
      await load();
      _Proof? proof;
      if (hasPin && currentPin == null) {
        proof = await _askBiometrics(
          pin == null ? 'Remove the borrd PIN' : 'Change the borrd PIN',
        );
        if (!proof.result.ok) return proof.result;
      }
      return _inTurn(() async {
        if (proof != null) {
          if (proof.firmLockCount != _firmLockCount) return _interrupted;
          // The prompt itself may have locked an open app.
          if (proof.wasOpen) _unlock();
        } else if (hasPin) {
          if (currentPin == null) return _proofNeeded;
          final lockCount = _lockCount;
          final checked = await _check(currentPin);
          if (!checked.ok) return checked;
          if (lockCount != _lockCount) return _interrupted;
        }
        return pin == null ? _removePin() : _savePin(pin);
      });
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
    _storeLost = false;
    _damaged = false;
    try {
      final text = await _store.read(_key);
      try {
        _pin = text == null ? null : PinRecord.parse(text);
        _problem = null;
      } catch (_) {
        _problem = 'The saved PIN is damaged and cannot be checked.';
        _damaged = true;
      }
    } catch (error) {
      _problem = '${_reason(error)} Your PIN cannot be checked.';
      _storeLost = error is SecureStoreException && !error.temporary;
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
    final hash = await _tryHash(pin, saved.salt, saved.iterations);
    if (hash == null) return _checkFailed;
    if (sameBytes(hash, saved.hash)) {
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

  LockResult _unlock() {
    if (_locked) {
      _locked = false;
      // Someone was here just now, so only the time from here on counts.
      if (_blurredAt != null) _blurredAt = _now();
      _tell();
    }
    return const LockResult.ok();
  }

  void _lock({required bool firm}) {
    if (!hasPin) return;
    _lockCount++;
    if (firm) _firmLockCount++;
    if (_locked) return;
    _locked = true;
    _tell();
  }

  /// Runs [job] unless the same one is still running, and shares its result.
  Future<LockResult> _once(Object key, Future<LockResult> Function() job) =>
      _checks[key] ??= job().whenComplete(() {
        _checks.remove(key);
      });

  /// Shares an open prompt that asks for the same thing, and waits for any
  /// other: a yes to unlocking is not a yes to removing the PIN.
  Future<_Proof> _askBiometrics(String reason) async {
    while (_prompt != null && _promptReason != reason) {
      await _prompt;
    }
    _promptReason = reason;
    return _prompt ??= _openPrompt(reason);
  }

  Future<_Proof> _openPrompt(String reason) async {
    final firmLockCount = _firmLockCount;
    final wasOpen = !_locked;
    var answer = BiometricResult.failed;
    try {
      answer = await _biometrics.authenticate(reason);
    } catch (_) {
      // Counts as failed.
    }
    _prompt = null;
    if (answer == BiometricResult.success && _leftAt != null) {
      // Someone was here just now, so only the time from here on counts.
      if (_leftDuringPrompt) {
        _returnsFromPrompt = true;
        _leftAt = _now();
      }
    }
    _leftDuringPrompt = false;
    if (answer == BiometricResult.success && _blurredAt != null) {
      _blurredAt = _now();
    }
    _blurredDuringPrompt = false;
    final result = switch (answer) {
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
    return (result: result, firmLockCount: firmLockCount, wasOpen: wasOpen);
  }

  /// Null when hashing itself broke.
  Future<Uint8List?> _tryHash(
    String pin,
    Uint8List salt,
    int iterations,
  ) async {
    try {
      return await _hash(pin, salt, iterations);
    } catch (_) {
      return null;
    }
  }

  Future<LockResult> _savePin(String pin) async {
    final random = Random.secure();
    final salt = Uint8List.fromList(
      List.generate(16, (_) => random.nextInt(256)),
    );
    final hash = await _tryHash(pin, salt, _iterations);
    if (hash == null) return _checkFailed;
    final saved = PinRecord(
      salt: salt,
      iterations: _iterations,
      hash: hash,
      scope: _scope,
      relockDelay: _relockDelay,
      failures: 0,
      lastFailure: _clock.now(),
    );
    final refused = await _write(saved, 'The PIN was not saved.');
    if (refused != null) return refused;
    _pin = saved;
    _problem = null;
    _storeLost = false;
    _damaged = false;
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
    _storeLost = false;
    _damaged = false;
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
  Future<LockResult?> _write(PinRecord? pin, String consequence) async {
    try {
      await _store.write(_key, pin?.toText());
      return null;
    } catch (error) {
      return LockResult.failed(
        LockFailure.storeUnavailable,
        '${_reason(error)} $consequence',
      );
    }
  }

  String _reason(Object error) => error is SecureStoreException
      ? error.message
      : 'The secure storage did not work.';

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

/// The answer of a biometric prompt, with how things stood when it opened.
typedef _Proof = ({LockResult result, int firmLockCount, bool wasOpen});

Duration Function() _stopwatch() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

const _invalidPin = LockResult.failed(
  LockFailure.invalidPin,
  'A PIN has 4 digits.',
);

const _interrupted = LockResult.failed(
  LockFailure.interrupted,
  'borrd was locked again. Try once more.',
);

const _checkFailed = LockResult.failed(
  LockFailure.checkFailed,
  'Something went wrong. Try again.',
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
