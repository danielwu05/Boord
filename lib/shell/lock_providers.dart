import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../platform/biometrics.dart';
import '../platform/files.dart';
import '../platform/secure_store.dart';
import '../ui/ui.dart';
import 'lock_controller.dart';
import 'lock_panel.dart';

// What the app gets from the operating system. Tests override these with the
// fakes that stand beside each of them.

final secureStoreProvider = Provider<SecureStore>((ref) => PluginSecureStore());

final biometricsProvider = Provider<Biometrics>((ref) => LocalBiometrics());

final filesProvider = Provider<Files>((ref) => const PickerFiles());

/// The app lock. Listen to it with a [ListenableBuilder]: the provider itself
/// never changes. `LockGate` loads it.
final lockProvider = Provider<LockController>((ref) {
  final lock = LockController(
    store: ref.watch(secureStoreProvider),
    biometrics: ref.watch(biometricsProvider),
    clock: ref.watch(clockProvider),
  );
  ref.onDispose(lock.dispose);
  return lock;
});

/// Asks for the PIN if something is locked, for actions that would show the
/// diary. True when nothing is locked, or no longer.
Future<bool> askToUnlock(BuildContext context) async {
  final lock = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(lockProvider);
  await lock.load();
  // The lock screen asks already. A dialog of its own would wait below it.
  if (lock.locksApp) await _opened(lock);
  if (!lock.isLocked) return true;
  if (!context.mounted) return false;
  await showBorrdDialog<void>(
    context,
    title: 'Unlock the diary first',
    builder: (context) =>
        LockPanel(onUnlocked: () => Navigator.of(context).pop()),
  );
  return !lock.isLocked;
}

Future<void> _opened(LockController lock) {
  final opened = Completer<void>();
  void check() {
    if (lock.locksApp || opened.isCompleted) return;
    lock.removeListener(check);
    opened.complete();
  }

  lock.addListener(check);
  return opened.future;
}
