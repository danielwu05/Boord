import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/store.dart';

/// What was written down about topics that are not graded yet, by topic id.
///
/// It is kept on this device only, and is still there after the app was closed.
final draftsProvider = Provider<TopicDrafts>((ref) {
  final drafts = TopicDrafts(ref.watch(storeProvider));
  ref.onDispose(drafts.flush);
  return drafts;
});

class TopicDrafts {
  TopicDrafts(this._store) {
    try {
      final stored = jsonDecode(_store.deviceValue(_key) ?? '{}');
      if (stored is! Map<String, Object?>) return;
      stored.forEach((topicId, text) {
        if (text is String) _texts[topicId] = text;
      });
    } on FormatException {
      // Damaged. The next change replaces it.
    }
  }

  static const _key = 'review.drafts';

  final Store _store;
  final _texts = <String, String>{};
  Timer? _timer;

  String textFor(String topicId) => _texts[topicId] ?? '';

  bool has(String topicId) => textFor(topicId).trim().isNotEmpty;

  /// Stored after a short pause in typing. Call [flush] when the app may close.
  void write(String topicId, String text) {
    if (text == textFor(topicId)) return;
    text.isEmpty ? _texts.remove(topicId) : _texts[topicId] = text;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), flush);
  }

  void remove(String topicId) {
    write(topicId, '');
    flush();
  }

  void flush() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    _store.setDeviceValue(_key, _texts.isEmpty ? null : jsonEncode(_texts));
  }
}
