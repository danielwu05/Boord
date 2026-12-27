import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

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

  /// Why the last change is not stored yet, or null when it is.
  final problem = ValueNotifier<String?>(null);

  /// Set by [dropGone]. Whoever changes an entry removes it, since the item is
  /// here again then.
  static const goneMark = 'gone';

  Timer? _timer;
  bool _isStored = true, _isClosed = false;

  /// Drops what belongs to deleted items. Call it once after the start of the
  /// app: an item that is gone for the first time then only gets a mark, because
  /// its deletion may be so recent that it can still be undone.
  void dropGone(bool Function(String id) exists) {
    var changed = false;
    for (final id in entries.keys.toList()) {
      final entry = entries[id]!;
      final hasMark = entry.containsKey(goneMark);
      if (exists(id)) {
        if (!hasMark) continue;
        entries[id] = {...entry}..remove(goneMark);
      } else if (hasMark) {
        entries.remove(id);
      } else {
        entries[id] = {...entry, goneMark: true};
      }
      changed = true;
    }
    if (changed) save();
  }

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
      if (!_isClosed) problem.value = null;
    } catch (e) {
      if (_isClosed) return;
      problem.value =
          'This could not be saved. It is tried again by itself. $e';
      _tryIn(const Duration(seconds: 5));
    }
  }

  /// Stores what is typed. Whether that failed, so that closing the app would
  /// lose it.
  bool isUnsaved() {
    flush();
    return !_isStored && entries.isNotEmpty;
  }

  void close() {
    _isClosed = true;
    flush();
    _timer?.cancel();
    problem.dispose();
  }

  void _tryIn(Duration wait) {
    _timer?.cancel();
    _timer = Timer(wait, flush);
  }
}
