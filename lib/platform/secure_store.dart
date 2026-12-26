import 'dart:async';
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

  /// The file whose deletion makes [key] count as never stored, for when the
  /// system keyring was lost for good. Null where a person cannot do that, or
  /// when nothing is marked as stored.
  Future<String?> markPath(String key);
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
/// Windows version, for one, deletes a file it cannot decrypt. So an empty
/// file marks each stored key. It holds no secret. A mark without a value is
/// always an error.
///
/// Two limits remain. A value that vanished together with its mark looks like
/// one that was never stored. And on Linux, where a missing keyring is normal,
/// an error without a mark means that nothing is stored.
class PluginSecureStore implements SecureStore {
  PluginSecureStore({
    this._plugin = _defaultPlugin,
    this._folder = _markFolder,
    this._patience = const Duration(minutes: 2),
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

  /// How long one call may take. On Linux the keyring may be waiting for
  /// someone to type its password.
  final Duration _patience;

  /// On iOS a device backup would carry the marks to a new phone, but not the
  /// values. The cache folder is left out of backups. iOS may empty it, but
  /// the next read marks the value again.
  static Future<Directory> _markFolder() =>
      defaultTargetPlatform == TargetPlatform.iOS
      ? getApplicationCacheDirectory()
      : getApplicationSupportDirectory();

  static bool get _onLinux => defaultTargetPlatform == TargetPlatform.linux;

  String get _place =>
      _onLinux ? 'system keyring' : 'secure storage of this device';

  Future<File> _mark(String key) async {
    final folder = await _folder().timeout(_patience);
    return File('${folder.path}/secure_store/$key.stored');
  }

  Future<String?> _get(String key) => _plugin.read(key: key).timeout(_patience);

  Future<void> _put(String key, String? value) =>
      _plugin.write(key: key, value: value).timeout(_patience);

  @override
  Future<String?> markPath(String key) async {
    if (!_onLinux || !await _isMarked(key)) return null;
    return (await _mark(key)).path;
  }

  @override
  Future<String?> read(String key) async {
    final String? value;
    try {
      value = await _get(key);
    } catch (error) {
      if (_onLinux && !await _isMarked(key)) return null;
      throw _explain(error);
    }
    if (value != null) {
      try {
        await (await _mark(key)).create(recursive: true);
      } catch (_) {
        // The value itself was read; the next read marks it again.
      }
      return value;
    }
    if (!await _isMarked(key)) return null;
    throw SecureStoreException('The $_place lost a value that borrd saved.');
  }

  @override
  Future<void> write(String key, String? value) async {
    final wasMarked = await _isMarked(key);
    String? earlier;
    var earlierKnown = false;
    try {
      earlier = await _get(key);
      earlierKnown = true;
    } on TimeoutException catch (error) {
      throw _explain(error);
    } catch (_) {
      // An unreadable value may be replaced, but is never deleted by mistake.
    }
    try {
      final mark = await _mark(key);
      // Marked last and unmarked first, so closing the app halfway never
      // leaves a mark without a value.
      if (value == null && wasMarked) await mark.delete();
      await _put(key, value);
      // The Linux version ignores a refused write, so look again.
      if (await _get(key) != value) {
        throw const FormatException('the value did not read back');
      }
      if (value != null) await mark.create(recursive: true);
    } catch (error) {
      final undone = _undo(key, earlier, known: earlierKnown, mark: wasMarked);
      // After a timeout the undo waits behind the stuck call, so do not.
      if (error is! TimeoutException) await undone;
      throw _explain(error);
    }
  }

  /// Puts back what was there before a failed write. Never throws: the first
  /// error is the one worth reporting.
  Future<void> _undo(
    String key,
    String? earlier, {
    required bool known,
    required bool mark,
  }) async {
    try {
      if (known) await _put(key, earlier);
    } catch (_) {}
    try {
      if (mark) await (await _mark(key)).create(recursive: true);
    } catch (_) {}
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
    if (error is TimeoutException) {
      return SecureStoreException('The $_place did not answer in time.', error);
    }
    return SecureStoreException('The $_place is not available.', error);
  }
}

/// Keeps values in memory for tests. Set [problem] to make the store fail.
class FakeSecureStore implements SecureStore {
  final values = <String, String>{};
  String? problem;

  /// What [markPath] answers for a stored key.
  String? mark;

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

  @override
  Future<String?> markPath(String key) async =>
      values.containsKey(key) ? mark : null;
}
