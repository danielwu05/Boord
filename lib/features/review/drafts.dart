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

/// How it went until the text was compared with the notes.
typedef Compared = ({int? answerMs, int? confidence});

class TopicDrafts {
  TopicDrafts(this._store) {
    try {
      final stored = jsonDecode(_store.deviceValue(_key) ?? '{}');
      if (stored is! Map<String, Object?>) return;
      stored.forEach((topicId, draft) {
        if (draft is! Map || draft['text'] is! String) return;
        _texts[topicId] = draft['text'] as String;
        if (draft['compared'] != true) return;
        final ms = draft['answerMs'], confidence = draft['confidence'];
        _compared[topicId] = (
          answerMs: ms is int ? ms : null,
          confidence: confidence is int ? confidence : null,
        );
      });
    } on FormatException {
      // Damaged. The next change replaces it.
    }
  }

  static const _key = 'review.drafts';

  final Store _store;
  final _texts = <String, String>{};
  final _compared = <String, Compared>{};
  Timer? _timer;

  String textFor(String topicId) => _texts[topicId] ?? '';

  bool has(String topicId) => textFor(topicId).trim().isNotEmpty;

  /// Null while the text was not compared yet.
  Compared? comparedOf(String topicId) =>
      has(topicId) ? _compared[topicId] : null;

  /// Stored after a short pause in typing. Call [flush] when the app may close.
  void write(String topicId, String text) {
    if (text == textFor(topicId)) return;
    text.isEmpty ? _texts.remove(topicId) : _texts[topicId] = text;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), _save);
  }

  /// Stores at once that the text was compared, or with null that it was not.
  /// Without a text there is nothing to go on with later.
  void setCompared(String topicId, Compared? compared) {
    compared == null || !has(topicId)
        ? _compared.remove(topicId)
        : _compared[topicId] = compared;
    _save();
  }

  void remove(String topicId) {
    _texts.remove(topicId);
    setCompared(topicId, null);
  }

  /// Stores typed text that is not stored yet.
  void flush() {
    if (_timer != null) _save();
  }

  void _save() {
    _timer?.cancel();
    _timer = null;
    _store.setDeviceValue(
      _key,
      _texts.isEmpty
          ? null
          : jsonEncode({
              for (final MapEntry(key: topicId, value: text) in _texts.entries)
                topicId: {
                  'text': text,
                  if (_compared[topicId] case final compared?) ...{
                    'compared': true,
                    'answerMs': compared.answerMs,
                    'confidence': compared.confidence,
                  },
                },
            }),
    );
  }
}
