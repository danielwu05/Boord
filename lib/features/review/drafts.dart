import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/unsaved.dart';
import 'kept_texts.dart';

/// What was written down about topics that are not graded yet, by topic id.
///
/// It is kept on this device only, and is still there after the app was closed.
final draftsProvider = Provider<TopicDrafts>((ref) {
  final drafts = TopicDrafts(ref.watch(storeProvider))
    ..dropGone((id) => ref.read(topicRepoProvider).get(id) != null);
  ref
    ..onDispose(ref.read(unsavedProvider).watch(drafts._kept.isUnsaved))
    ..onDispose(drafts.dispose);
  return drafts;
});

/// How it went until the text was compared with the notes.
typedef Compared = ({int? answerMs, int? confidence});

class TopicDrafts {
  TopicDrafts(Store store) : _kept = KeptTexts(store, 'review.drafts');

  final KeptTexts _kept;

  /// Why what was written is not stored, or null.
  ValueListenable<String?> get problem => _kept.problem;

  /// See [KeptTexts.dropGone].
  void dropGone(bool Function(String topicId) exists) => _kept.dropGone(exists);

  String textFor(String topicId) => switch (_kept.entries[topicId]?['text']) {
    final String text => text,
    _ => '',
  };

  bool has(String topicId) => textFor(topicId).trim().isNotEmpty;

  /// Null while the text was not compared yet.
  Compared? comparedOf(String topicId) {
    final draft = _kept.entries[topicId];
    if (!has(topicId) || draft?['compared'] != true) return null;
    final ms = draft!['answerMs'], confidence = draft['confidence'];
    return (
      answerMs: ms is int ? ms : null,
      confidence: confidence is int ? confidence : null,
    );
  }

  /// Stored after a short pause in typing. Call [flush] when the app may close.
  void write(String topicId, String text) {
    if (text == textFor(topicId)) return;
    if (text.isEmpty) {
      _kept.entries.remove(topicId);
    } else {
      _kept.entries[topicId] = {...?_kept.entries[topicId], 'text': text}
        ..remove(KeptTexts.goneMark);
    }
    _kept.saveSoon();
  }

  /// Stores at once that the text was compared, or with null that it was not.
  /// Without a text there is nothing to go on with later.
  void setCompared(String topicId, Compared? compared) {
    if (_kept.entries.containsKey(topicId)) {
      _kept.entries[topicId] = {
        'text': textFor(topicId),
        if (compared != null && has(topicId)) ...{
          'compared': true,
          'answerMs': compared.answerMs,
          'confidence': compared.confidence,
        },
      };
    }
    _kept.save();
  }

  void remove(String topicId) {
    _kept.entries.remove(topicId);
    _kept.save();
  }

  /// Stores typed text that is not stored yet.
  void flush() => _kept.flush();

  void dispose() => _kept.close();
}
