import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';

/// Calls the [onExit] callback when the app ends, after everything that listens
/// to its lifecycle has saved and nothing refused to exit.
///
/// A listener cannot do this: it does not know what others answer, and editors
/// that opened later are asked after it.
///
/// A phone never asks. There the store stays open until the system ends the
/// app, since an app that was only detached can be shown again.
mixin ExitBinding on WidgetsBinding {
  /// For saves that listeners put off for a moment, and for what follows a save.
  static const _settles = Duration(milliseconds: 50);

  VoidCallback? _onExit;
  bool _hasEnded = false;

  set onExit(VoidCallback? callback) {
    _onExit = callback;
    _hasEnded = false;
  }

  @override
  Future<AppExitResponse> handleRequestAppExit() async {
    final response = await super.handleRequestAppExit();
    if (response == AppExitResponse.exit) {
      await Future<void>.delayed(_settles);
      _exit();
    }
    return response;
  }

  void _exit() {
    final callback = _onExit;
    if (callback == null || _hasEnded) return;
    _hasEnded = true;
    callback();
  }

  /// Keeps the last picture on screen, since widgets can read nothing any more.
  @override
  void drawFrame() {
    if (!_hasEnded) super.drawFrame();
  }
}

/// The binding of the app.
class BorrdBinding extends WidgetsFlutterBinding with ExitBinding {}
