import 'dart:async';

/// Turns away the second tap of a double tap. What was tapped leaves its
/// place in the list, so that tap would hit the row that takes it.
class TickGuard {
  static const _wait = Duration(milliseconds: 300);

  Timer? _timer;

  /// Whether a tick counts now.
  bool take() {
    if (_timer?.isActive ?? false) return false;
    _timer = Timer(_wait, () {});
    return true;
  }

  void dispose() => _timer?.cancel();
}
