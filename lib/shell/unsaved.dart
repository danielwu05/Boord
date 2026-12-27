import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import 'app_message.dart';

/// Says whether something typed would be lost if the app closed now. What can
/// still be saved is saved first.
typedef UnsavedCheck = bool Function();

/// Knows the editors that hold something unsaved, so that closing the window is
/// refused once, with a message. Closing it again while the message is there
/// goes through.
final unsavedProvider = Provider<Unsaved>((ref) {
  final unsaved = Unsaved._(ref);
  final lifecycle = AppLifecycleListener(
    onExitRequested: () async =>
        unsaved._mayExit() ? AppExitResponse.exit : AppExitResponse.cancel,
  );
  // Saving is what usually makes the message untrue.
  final changes = ref
      .watch(storeProvider)
      .changes
      .listen((_) => unsaved._reconsider());
  ref.onDispose(() {
    lifecycle.dispose();
    changes.cancel();
  });
  return unsaved;
});

class Unsaved {
  Unsaved._(this._ref);

  static const message =
      'Something you typed is not saved yet. Closing again loses it.';

  final Ref _ref;
  final _checks = <Object, UnsavedCheck>{};
  bool _refused = false;

  /// Asks [check] when the app is about to close, until the result is called.
  VoidCallback watch(UnsavedCheck check) {
    final key = Object();
    _checks[key] = check;
    return () {
      _checks.remove(key);
      _reconsider();
    };
  }

  bool _mayExit() {
    // All of them, since each may save something.
    final unsaved = [for (final check in _checks.values) check()];
    if (!unsaved.contains(true)) return true;
    final messages = _ref.read(appMessageProvider.notifier);
    if (_refused && messages.isShowing(this)) return true;
    _refused = true;
    messages.show(this, message);
    return false;
  }

  void _reconsider() {
    if (!_refused) return;
    // Not at once, since widgets may be being removed.
    scheduleMicrotask(() {
      if (!_ref.mounted || !_refused) return;
      if (_checks.values.any((check) => check())) return;
      _refused = false;
      _ref.read(appMessageProvider.notifier).clear(this);
    });
  }
}

/// [Unsaved.watch] for a function that shows an editor. Call the result when it
/// ends.
VoidCallback watchUnsaved(BuildContext context, UnsavedCheck isUnsaved) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(unsavedProvider).watch(isUnsaved);
