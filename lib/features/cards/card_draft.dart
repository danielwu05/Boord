import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/model.dart' show readIntOrNull;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/unsaved.dart';
import '../review/kept_texts.dart';

/// What was typed into the card editor and not saved, by card id. A new card
/// has an empty id.
final cardDraftsProvider = Provider<KeptTexts>((ref) {
  final kept = KeptTexts(ref.watch(storeProvider), 'cards.drafts')
    ..dropGone(
      (id) => id.isEmpty || ref.read(flashcardRepoProvider).get(id) != null,
    );
  ref
    ..onDispose(ref.read(unsavedProvider).watch(kept.isUnsaved))
    ..onDispose(kept.close);
  return kept;
});

/// Stands for a topic that is made together with the card.
const newTopicId = '+';

/// What the card editor holds. It outlives the dialog, so that a dialog closed
/// by accident can open again with it, and [keep] makes it outlive the app.
class CardDraft {
  CardDraft(this.base, this._kept, {String? topicId}) : _openedFor = topicId {
    _clear();
    final entry = _kept.entries[_id];
    if (entry == null) return;
    String? text(String key) => switch (entry[key]) {
      final String text => text,
      _ => null,
    };
    front = text('front') ?? front;
    back = text('back') ?? back;
    // Null when it was still to be chosen.
    if (entry.containsKey('topicId')) this.topicId = text('topicId');
    newTopic = text('newTopic') ?? '';
    newTag = text('newTag') ?? '';
    newTagColor = readIntOrNull(entry['newTagColor']);
    if (entry['tags'] case final List<Object?> ids) {
      tags = ids.whereType<String>().toList();
    }
    if (entry['was'] case final Map<String, Object?> was) _was.addAll(was);
    isFromLastTime = !isClean;
    // The card has caught up with it, so it is no longer unsaved.
    if (isClean) forget();
    guessesTopic = !isFromLastTime;
  }

  /// The card as it was when the editor opened, or null for a new one.
  final Flashcard? base;
  final KeptTexts _kept;

  /// The topic to add cards to when nothing else was typed.
  final String? _openedFor;

  late String front, back, newTopic, newTag;
  late String? topicId;

  /// The colour picked for [newTag], or null for the next one.
  int? newTagColor;
  late List<String> tags;

  /// What the changed fields of the card held when they were changed.
  final _was = <String, Object?>{};

  /// Whether this was typed before the app was closed.
  bool isFromLastTime = false;

  /// Whether a likely topic may be filled in when there is none. Not when the
  /// one that was chosen is gone.
  bool guessesTopic = true;

  /// Whether the card was saved or deleted, which ends the editor.
  bool isDone = false;

  String get _id => base?.id ?? '';

  /// Why what was typed is not stored on this device, or null.
  ValueListenable<String?> get problem => _kept.problem;

  void _clear() {
    front = base?.front ?? '';
    back = base?.back ?? '';
    topicId = base?.topicId ?? _openedFor;
    tags = [...?base?.tags];
    newTopic = newTag = '';
    newTagColor = null;
  }

  bool get isClean {
    if (isDone) return true;
    if (newTag.trim().isNotEmpty) return false;
    return base == null
        ? front.trim().isEmpty && back.trim().isEmpty && newTopic.trim().isEmpty
        : _changes.isEmpty;
  }

  Map<String, Object?> get _values => {
    'front': front,
    'back': back,
    'topicId': topicId,
    'tags': tags,
  };

  Map<String, Object?> get _baseValues => {
    'front': base?.front,
    'back': base?.back,
    'topicId': base?.topicId,
    'tags': base?.tags,
  };

  /// The fields that differ from [base], which are all for a new card.
  Map<String, Object?> get _changes {
    if (base == null) return _values;
    final before = _baseValues;
    return {
      for (final MapEntry(:key, :value) in _values.entries)
        if (!_isSame(value, before[key])) key: value,
    };
  }

  static bool _isSame(Object? a, Object? b) => a is List && b is List
      ? a.length == b.length && a.toSet().containsAll(b)
      : a == b;

  /// The fields that this would replace although they were changed elsewhere
  /// after it was typed.
  List<String> get replaced {
    if (base == null) return const [];
    final now = _baseValues;
    return [
      for (final field in _changes.keys)
        if (_was.containsKey(field) && !_isSame(_was[field], now[field])) field,
    ];
  }

  /// Call after each change. Only what differs from [base] is kept, so that a
  /// newer version of the card shows through.
  void keep() {
    if (isClean) return forget();
    final changes = _changes;
    if (base != null) {
      final now = _baseValues;
      _was.removeWhere((field, _) => !changes.containsKey(field));
      for (final field in changes.keys) {
        _was.putIfAbsent(field, () => now[field]);
      }
    }
    _kept.entries[_id] = {
      ...changes,
      if (_was.isNotEmpty) 'was': {..._was},
      'newTopic': newTopic,
      'newTag': newTag,
      'newTagColor': ?newTagColor,
    };
    _kept.saveSoon();
  }

  /// Keeps nothing for the next time.
  void forget() {
    _was.clear();
    if (_kept.entries.remove(_id) != null) _kept.save();
  }

  /// Starts again from [base], or from an empty card in the topic that the
  /// editor was opened for.
  void discard() {
    _clear();
    isFromLastTime = false;
    guessesTopic = true;
    forget();
  }

  void flush() => _kept.flush();
}
