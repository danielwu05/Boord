import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Small secrets kept by the operating system on this device only.
abstract class SecureStore {
  /// The value of [key], or null when nothing is stored under it.
  ///
  /// Throws a [SecureStoreException] when a value was stored but cannot be
  /// read, so null never hides a failure.
  Future<String?> read(String key);

  /// Stores [value], or removes the key when it is null.
  ///
  /// Throws a [SecureStoreException] unless the change really took place.
  Future<void> write(String key, String? value);
}

class SecureStoreException implements Exception {
  const SecureStoreException(this.message, [this.cause]);

  /// A sentence that can be shown to the user.
  final String message;
  final Object? cause;

  @override
  String toString() => 'SecureStoreException: $message ($cause)';
}

/// The system keyring, keychain or keystore.
///
/// The plugin alone cannot tell "nothing stored" from "stored but lost": the
/// Windows version deletes a file it cannot decrypt, and a missing Linux
/// keyring fails even when nothing was ever saved. So an empty file next to
/// the app's data marks each stored key. It holds no secret.
class PluginSecureStore implements SecureStore {
  PluginSecureStore({
    this._plugin = _defaultPlugin,
    this._folder = getApplicationSupportDirectory,
  });

  static const _defaultPlugin = FlutterSecureStorage(
    // The default erases everything when one value cannot be decrypted.
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    // The data protection keychain needs a provisioning profile.
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
      usesDataProtectionKeychain: false,
    ),
  );

  final FlutterSecureStorage _plugin;
  final Future<Directory> Function() _folder;

  /// Android, iOS and macOS report every failure, so an empty answer there
  /// means nothing is stored, even if a mark came along in a device backup.
  bool get _emptyIsCertain => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => true,
    _ => false,
  };

  String get _place => defaultTargetPlatform == TargetPlatform.linux
      ? 'system keyring'
      : 'secure storage of this device';

  Future<File> _mark(String key) async =>
      File('${(await _folder()).path}/secure_store/$key.stored');

  @override
  Future<String?> read(String key) async {
    final String? value;
    try {
      value = await _plugin.read(key: key);
    } catch (error) {
      if (await _isMarked(key)) throw _explain(error);
      return null;
    }
    if (value != null) {
      try {
        await (await _mark(key)).create(recursive: true);
      } catch (_) {
        // The value itself was read; the next read marks it again.
      }
      return value;
    }
    if (_emptyIsCertain || !await _isMarked(key)) return null;
    throw SecureStoreException('The $_place lost a value that borrd saved.');
  }

  @override
  Future<void> write(String key, String? value) async {
    final wasMarked = await _isMarked(key);
    try {
      final mark = await _mark(key);
      // The mark is only there while a value is, so closing the app halfway
      // never leaves a mark without a value.
      if (value == null && wasMarked) await mark.delete();
      await _plugin.write(key: key, value: value);
      // The Linux version ignores a refused write, so look again.
      if (await _plugin.read(key: key) != value) {
        throw const FormatException('the value did not read back');
      }
      if (value != null) await mark.create(recursive: true);
    } catch (error) {
      await _undo(key, wasMarked: wasMarked);
      throw _explain(error);
    }
  }

  /// After a failed write: a key that held a value still counts as stored, and
  /// a new one leaves nothing behind.
  Future<void> _undo(String key, {required bool wasMarked}) async {
    try {
      if (wasMarked) {
        await (await _mark(key)).create(recursive: true);
      } else {
        await _plugin.delete(key: key);
      }
    } catch (_) {
      // The first error is the one worth reporting.
    }
  }

  Future<bool> _isMarked(String key) async {
    try {
      return await (await _mark(key)).exists();
    } catch (error) {
      throw _explain(error);
    }
  }

  SecureStoreException _explain(Object error) {
    if (error is PlatformException && error.code == 'KeyringLocked') {
      return SecureStoreException(
        'The $_place is locked. Unlock it and try again.',
        error,
      );
    }
    return SecureStoreException('The $_place is not available.', error);
  }
}

/// Keeps values in memory for tests. Set [problem] to make the store fail.
class FakeSecureStore implements SecureStore {
  final values = <String, String>{};
  String? problem;

  @override
  Future<String?> read(String key) async {
    if (problem case final problem? when values.containsKey(key)) {
      throw SecureStoreException(problem);
    }
    return values[key];
  }

  @override
  Future<void> write(String key, String? value) async {
    if (problem case final problem?) throw SecureStoreException(problem);
    value == null ? values.remove(key) : values[key] = value;
  }
}
