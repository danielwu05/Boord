import 'dart:async';
import 'dart:convert';

import '../../data/store.dart';

/// Unfinished texts by the id of what they belong to, kept on this device only
/// and still there after the app was closed.
///
/// Storing never throws. What could not be stored stays in [entries] and is
/// tried again until it is.
class KeptTexts {
  KeptTexts(this._store, this._key) {
    try {
      final stored = jsonDecode(_store.deviceValue(_key) ?? '{}');
      if (stored is! Map<String, Object?>) return;
      stored.forEach((id, entry) {
        if (entry is Map<String, Object?>) entries[id] = entry;
      });
    } on FormatException {
      // Damaged. The next change replaces it.
    }
  }

  final Store _store;
  final String _key;

  /// JSON objects. Call [save] or [saveSoon] after a change.
  final entries = <String, Map<String, Object?>>{};

  Timer? _timer;
  bool _isStored = true, _isClosed = false;

  /// Stores after a short pause in typing. Call [flush] when the app may close.
  void saveSoon() {
    _isStored = false;
    _tryIn(const Duration(milliseconds: 500));
  }

  void save() {
    _isStored = false;
    flush();
  }

  /// Stores what is not stored yet.
  void flush() {
    if (_isStored) return;
    _timer?.cancel();
    try {
      _store.setDeviceValue(_key, entries.isEmpty ? null : jsonEncode(entries));
      _isStored = true;
    } catch (_) {
      _tryIn(const Duration(seconds: 5));
    }
  }

  void close() {
    _isClosed = true;
    flush();
    _timer?.cancel();
  }

  void _tryIn(Duration wait) {
    _timer?.cancel();
    if (!_isClosed) _timer = Timer(wait, flush);
  }
}
