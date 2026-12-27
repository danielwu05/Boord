import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../review/kept_texts.dart';

/// What was typed into the card editor and not saved, by card id. A new card
/// has an empty id.
final cardDraftsProvider = Provider<KeptTexts>((ref) {
  final kept = KeptTexts(ref.watch(storeProvider), 'cards.drafts');
  ref.onDispose(kept.close);
  return kept;
});

/// Stands for a topic that is made together with the card.
const newTopicId = '+';

/// What the card editor holds. It outlives the dialog, so that a dialog closed
/// by accident can open again with it, and [keep] makes it outlive the app.
class CardDraft {
  CardDraft(this.base, this._kept, {String? topicId}) {
    _clear(topicId);
    final entry = _kept.entries[_id];
    if (entry == null) return;
    String? text(String key) => switch (entry[key]) {
      final String text => text,
      _ => null,
    };
    front = text('front') ?? front;
    back = text('back') ?? back;
    this.topicId = text('topicId') ?? this.topicId;
    newTopic = text('newTopic') ?? '';
    newTag = text('newTag') ?? '';
    if (entry['tags'] case final List<Object?> ids) {
      tags = ids.whereType<String>().toList();
    }
    isFromLastTime = !isClean;
  }

  /// The card as it was when the editor opened, or null for a new one.
  final Flashcard? base;
  final KeptTexts _kept;

  late String front, back, newTopic, newTag;
  late String? topicId;
  late List<String> tags;

  /// Whether this was typed before the app was closed.
  bool isFromLastTime = false;

  /// Whether the card was saved or deleted, which ends the editor.
  bool isDone = false;

  String get _id => base?.id ?? '';

  void _clear(String? topic) {
    front = base?.front ?? '';
    back = base?.back ?? '';
    topicId = topic ?? base?.topicId;
    tags = [...?base?.tags];
    newTopic = newTag = '';
  }

  bool get isClean {
    if (isDone) return true;
    if (newTag.trim().isNotEmpty) return false;
    final card = base;
    if (card == null) {
      return front.trim().isEmpty &&
          back.trim().isEmpty &&
          newTopic.trim().isEmpty;
    }
    return front == card.front &&
        back == card.back &&
        topicId == card.topicId &&
        _hasSameTags(card);
  }

  bool _hasSameTags(Flashcard card) =>
      tags.length == card.tags.length && tags.toSet().containsAll(card.tags);

  /// Call after each change. Only what differs from [base] is kept, so that a
  /// newer version of the card shows through.
  void keep() {
    if (isClean) return forget();
    final card = base;
    _kept.entries[_id] = {
      if (front != card?.front) 'front': front,
      if (back != card?.back) 'back': back,
      if (topicId != card?.topicId) 'topicId': topicId,
      if (card == null || !_hasSameTags(card)) 'tags': tags,
      'newTopic': newTopic,
      'newTag': newTag,
    };
    _kept.saveSoon();
  }

  /// Keeps nothing for the next time.
  void forget() {
    if (_kept.entries.remove(_id) != null) _kept.save();
  }

  /// Starts again from [base], or from an empty card in the same topic.
  void discard() {
    final hasTopic = base == null && topicId != newTopicId;
    _clear(hasTopic ? topicId : null);
    isFromLastTime = false;
    forget();
  }

  void flush() => _kept.flush();
}
