import 'package:borrd/platform/biometrics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';

class _Plugin extends LocalAuthentication {
  int calls = 0;
  List<BiometricType> enrolled = [BiometricType.strong];
  bool answer = true;
  Object? error;
  bool? biometricOnly;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async {
    calls++;
    if (error case final error?) throw error;
    return enrolled;
  }

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    calls++;
    this.biometricOnly = biometricOnly;
    if (error case final error?) throw error;
    return answer;
  }
}

void main() {
  late _Plugin plugin;
  late LocalBiometrics biometrics;

  setUp(() {
    plugin = _Plugin();
    biometrics = LocalBiometrics(plugin: plugin);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Linux is unavailable without calling the plugin', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(await biometrics.available(), isFalse);
    expect(await biometrics.authenticate('why'), BiometricResult.unavailable);
    expect(plugin.calls, 0);
  });

  test('available needs something enrolled', () async {
    expect(await biometrics.available(), isTrue);
    plugin.enrolled = [];
    expect(await biometrics.available(), isFalse);
    plugin.error = StateError('broken');
    expect(await biometrics.available(), isFalse);
  });

  test('only a true answer is a success', () async {
    expect(await biometrics.authenticate('why'), BiometricResult.success);
    plugin.answer = false;
    expect(await biometrics.authenticate('why'), BiometricResult.failed);
  });

  test('every error becomes a result other than success', () async {
    const expected = {
      LocalAuthExceptionCode.userCanceled: BiometricResult.cancelled,
      LocalAuthExceptionCode.systemCanceled: BiometricResult.cancelled,
      LocalAuthExceptionCode.temporaryLockout: BiometricResult.lockedOut,
      LocalAuthExceptionCode.biometricLockout: BiometricResult.lockedOut,
      LocalAuthExceptionCode.noBiometricsEnrolled: BiometricResult.unavailable,
      LocalAuthExceptionCode.noBiometricHardware: BiometricResult.unavailable,
    };
    for (final code in LocalAuthExceptionCode.values) {
      plugin.error = LocalAuthException(code: code);
      final result = await biometrics.authenticate('why');
      expect(result, isNot(BiometricResult.success), reason: code.name);
      if (expected[code] case final wanted?) expect(result, wanted);
    }
    plugin.error = UnsupportedError('no');
    expect(await biometrics.authenticate('why'), BiometricResult.failed);
  });

  test(
    'the device passcode is not accepted, except by Windows Hello',
    () async {
      await biometrics.authenticate('why');
      expect(plugin.biometricOnly, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await biometrics.authenticate('why');
      expect(plugin.biometricOnly, isFalse);
    },
  );
}
