import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/platform/biometrics.dart';
import 'package:borrd/platform/files.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock_controller.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart';

/// Fakes for everything the lock and the files need from the system.
class FakeSystem {
  FakeSystem(this.clock);

  final Clock clock;
  final store = FakeSecureStore();
  final biometrics = CountedBiometrics();
  final files = FailingFiles();
  Duration uptime = Duration.zero;

  /// A lock as after a start, with a quick hash: the real one uses an isolate,
  /// which does not end in a widget test.
  LockController newLock() => LockController(
    store: store,
    biometrics: biometrics,
    clock: clock,
    uptime: () => uptime,
    hash: (pin, salt, _) async => Uint8List.fromList(
      sha256.convert([...salt, ...utf8.encode(pin)]).bytes,
    ),
  );

  /// Stores [pin] as an earlier run of the app would have.
  Future<void> setPin(
    String pin, {
    LockScope scope = LockScope.app,
    RelockDelay delay = RelockDelay.none,
  }) async {
    final lock = newLock();
    await lock.setScope(scope);
    await lock.setRelockDelay(delay);
    await lock.setPin(pin);
    lock.dispose();
  }

  List<Override> overrides({LockController? lock}) => [
    secureStoreProvider.overrideWithValue(store),
    biometricsProvider.overrideWithValue(biometrics),
    filesProvider.overrideWithValue(files),
    lockProvider.overrideWith((ref) {
      final used = lock ?? newLock();
      ref.onDispose(used.dispose);
      return used;
    }),
  ];
}

class CountedBiometrics extends FakeBiometrics {
  int prompts = 0;

  /// Keeps the prompt open until this completes.
  Future<void>? open;

  @override
  Future<BiometricResult> authenticate(String reason) async {
    prompts++;
    await open;
    return super.authenticate(reason);
  }
}

class FailingFiles extends FakeFiles {
  bool fails = false;

  /// Keeps the system's dialogs open until this completes.
  Future<void>? open;

  /// Whether a dialog was opened.
  bool asked = false;

  /// What the last picked file had to start with.
  List<int>? askedStart;

  @override
  Future<PickedFile?> pick(
    List<String> extensions, {
    List<int> start = const [],
  }) async {
    asked = true;
    askedStart = start;
    await open;
    return super.pick(extensions, start: start);
  }

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    asked = true;
    await open;
    if (fails) throw const FilesException('The file could not be saved.');
    return super.save(name, bytes);
  }
}
