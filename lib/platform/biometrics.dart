import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

enum BiometricResult { success, failed, cancelled, lockedOut, unavailable }

/// Fingerprint or face checks by the operating system.
abstract class Biometrics {
  /// Whether [authenticate] can work now: supported and set up.
  Future<bool> available();

  /// Asks the user to prove who they are. [reason] is shown in the prompt.
  /// Never throws: every problem is a result other than success.
  Future<BiometricResult> authenticate(String reason);
}

class LocalBiometrics implements Biometrics {
  LocalBiometrics({LocalAuthentication? plugin})
    : _plugin = plugin ?? LocalAuthentication();

  final LocalAuthentication _plugin;

  /// local_auth has no Linux version, so the plugin is never called there.
  bool get _supported => switch (defaultTargetPlatform) {
    TargetPlatform.linux || TargetPlatform.fuchsia => false,
    _ => true,
  };

  @override
  Future<bool> available() async {
    if (!_supported) return false;
    try {
      return (await _plugin.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<BiometricResult> authenticate(String reason) async {
    if (!_supported) return BiometricResult.unavailable;
    try {
      final passed = await _plugin.authenticate(
        localizedReason: reason,
        // Windows Hello always offers its own PIN and refuses this option.
        biometricOnly: defaultTargetPlatform != TargetPlatform.windows,
      );
      return passed ? BiometricResult.success : BiometricResult.failed;
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.userRequestedFallback ||
        LocalAuthExceptionCode.timeout => BiometricResult.cancelled,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => BiometricResult.lockedOut,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable ||
        LocalAuthExceptionCode.uiUnavailable => BiometricResult.unavailable,
        _ => BiometricResult.failed,
      };
    } catch (_) {
      return BiometricResult.failed;
    }
  }
}

/// Answers with [result] in tests. Unavailable until a test sets it.
class FakeBiometrics implements Biometrics {
  BiometricResult result = BiometricResult.unavailable;

  @override
  Future<bool> available() async => result != BiometricResult.unavailable;

  @override
  Future<BiometricResult> authenticate(String reason) async => result;
}
