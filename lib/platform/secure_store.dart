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
  const SecureStoreException(
    this.message, {
    this.cause,
    this.temporary = false,
  });

  /// A sentence that can be shown to the user.
  final String message;
  final Object? cause;

  /// Whether waiting or unlocking the keyring may help, so that nothing should
  /// be given up as lost.
  final bool temporary;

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

  /// What each key should hold after the last write in this run: the new value,
  /// or the earlier one if the write failed. Keys whose earlier value could
  /// not be read are left out.
  final _wanted = <String, String?>{};
  Future<void> _queue = Future.value();

  static bool get _onLinux => defaultTargetPlatform == TargetPlatform.linux;

  String get _place =>
      _onLinux ? 'system keyring' : 'secure storage of this device';

  Future<File> _mark(String key) async {
    final folder = await _folder().timeout(_patience);
    return File('${folder.path}/secure_store/$key.stored');
  }

  Future<String?> _get(String key) => _plugin.read(key: key).timeout(_patience);

  Future<void> _put(String key, String? value) {
    final call = _plugin.write(key: key, value: value);
    return call.timeout(
      _patience,
      onTimeout: () {
        // It may still take effect, even after a later write.
        unawaited(
          call.then((_) {}, onError: (_) {}).then((_) => _restoreLater(key)),
        );
        throw TimeoutException(null, _patience);
      },
    );
  }

  /// Runs [job] after the ones before it, so late repairs, reads and writes
  /// never mix.
  Future<T> _inTurn<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<String?> markPath(String key) async {
    if (!_onLinux || !await _isMarked(key)) return null;
    return (await _mark(key)).path;
  }

  @override
  Future<String?> read(String key) => _inTurn(() => _read(key));

  @override
  Future<void> write(String key, String? value) =>
      _inTurn(() => _write(key, value));

  Future<String?> _read(String key) async {
    final String? value;
    try {
      value = await _get(key);
    } catch (error) {
      if (_onLinux && !await _isMarked(key)) return null;
      throw _explain(error);
    }
    // A value that only a late call brought back is about to go again.
    final unwanted = _wanted.containsKey(key) && _wanted[key] == null;
    if (value != null && !unwanted) {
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

  Future<void> _write(String key, String? value) async {
    final wasMarked = await _isMarked(key);
    try {
      final earlier = await _get(key);
      _wanted.putIfAbsent(key, () => earlier);
    } on TimeoutException catch (error) {
      throw _explain(error);
    } catch (_) {
      // An unreadable value may be replaced, but is never deleted by mistake.
    }
    var answered = false;
    try {
      final mark = await _mark(key);
      // Marked last and unmarked first, so closing the app halfway never
      // leaves a mark without a value.
      if (value == null && wasMarked) await mark.delete();
      await _put(key, value);
      answered = true;
      // The Linux version ignores a refused write, so look again.
      if (await _get(key) != value) {
        throw const FormatException('the value did not read back');
      }
      if (value != null) await mark.create(recursive: true);
      _wanted[key] = value;
    } catch (error) {
      // The mark is settled here, before anyone can try again. Late repairs
      // only touch the value.
      if (wasMarked) await _markAgain(key);
      if (error is! TimeoutException) {
        await _restore(key);
      } else if (answered) {
        unawaited(_restoreLater(key));
      }
      throw _explain(error);
    }
  }

  Future<void> _markAgain(String key) async {
    try {
      await (await _mark(key)).create(recursive: true);
    } catch (_) {
      // The error of the write is the one worth reporting.
    }
  }

  /// Makes the store hold what is wanted, after a write that failed or came
  /// too late. Never throws.
  Future<void> _restore(String key) async {
    if (!_wanted.containsKey(key)) return;
    try {
      await _put(key, _wanted[key]);
    } catch (_) {
      // The error of the write is the one worth reporting.
    }
  }

  Future<void> _restoreLater(String key) => _inTurn(() => _restore(key));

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
        cause: error,
        temporary: true,
      );
    }
    if (error is TimeoutException) {
      return SecureStoreException(
        'The $_place did not answer in time. '
        '${_onLinux ? 'Unlock it and try again.' : 'Try again.'}',
        cause: error,
        temporary: true,
      );
    }
    return SecureStoreException('The $_place is not available.', cause: error);
  }
}

/// Keeps values in memory for tests. Set [problem] to make the store fail.
class FakeSecureStore implements SecureStore {
  final values = <String, String>{};
  String? problem;

  /// Whether the [problem] may go away by itself.
  bool temporary = false;

  /// What [markPath] answers for a stored key.
  String? mark;

  @override
  Future<String?> read(String key) async {
    if (problem case final problem? when values.containsKey(key)) {
      throw SecureStoreException(problem, temporary: temporary);
    }
    return values[key];
  }

  @override
  Future<void> write(String key, String? value) async {
    if (problem case final problem?) {
      throw SecureStoreException(problem, temporary: temporary);
    }
    value == null ? values.remove(key) : values[key] = value;
  }

  @override
  Future<String?> markPath(String key) async =>
      values.containsKey(key) ? mark : null;
}
