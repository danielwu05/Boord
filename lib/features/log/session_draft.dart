import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../shell/unsaved.dart';
import '../../ui/ui.dart' show full;

/// What is typed in the form for a new session. It is kept while the app runs,
/// so that nothing is lost on a look at another page.
final sessionDraftProvider = Provider<SessionDraft>((ref) {
  final draft = SessionDraft();
  ref
    ..onDispose(ref.read(unsavedProvider).watch(() => draft.isChanged))
    ..onDispose(draft.dispose);
  return draft;
});

/// What a session form holds, for a new session or for [session].
class SessionDraft {
  SessionDraft() {
    topic.addListener(_forget);
  }

  /// With a [conflict] in the notes, all versions are put in the text, for the
  /// user to keep what they want.
  SessionDraft.of(StudySession this.session, Topic? topic, {this.conflict}) {
    this.topic.addListener(_forget);
    grade = session!.grade;
    minutes.text = '${session!.minutes}';
    notes.text =
        conflict?.versions
            .map((version) => version.value)
            .whereType<String>()
            .join('\n\n') ??
        session!.notes;
    if (topic != null) pick(topic);
    _start = _typed;
  }

  StudySession? session;
  FieldConflict? conflict;

  /// The name of a topic, new or not.
  final topic = TextEditingController();
  final minutes = TextEditingController();
  final notes = TextEditingController();

  /// 1 to 4, or null for a session without a review.
  int? grade;

  /// The topic that was picked or typed in full, with its name and the text of
  /// the field then. It counts while the field holds that text, also when the
  /// topic is renamed or deleted meanwhile.
  String? _pickedId, _pickedName, _pickedText;

  (String, String, String, int?) _start = ('', '', '', null);
  (String, String, String, int?) get _typed =>
      (topic.text, minutes.text, notes.text, grade);
  bool get isChanged => _typed != _start;
  bool get isPicked => _pickedId != null;

  void pick(Topic picked) {
    _pickedId = picked.id;
    topic.text = _pickedName = _pickedText = picked.name;
  }

  void _forget() {
    if (topic.text != _pickedText) {
      _pickedId = _pickedName = _pickedText = null;
    }
  }

  /// Keeps up with [topics]: a name typed in full counts as picked, and a
  /// picked topic shows the name that it has now. Neither is typing.
  void follow(List<Topic> topics) {
    if (!isPicked) {
      if (topicIn(topics) case final named?) {
        _pickedId = named.id;
        _pickedName = named.name;
        _pickedText = topic.text;
      }
      return;
    }
    final picked = topics.byId(_pickedId);
    if (picked == null || picked.name == _pickedName) return;
    final (name, minutes, notes, grade) = _start;
    if (name == _pickedText) _start = (picked.name, minutes, notes, grade);
    topic.text = _pickedName = _pickedText = picked.name;
  }

  /// The topic that is picked or named, or null when there is none like it.
  Topic? topicIn(List<Topic> topics) {
    if (isPicked) return topics.byId(_pickedId);
    final name = topic.text.trim().toLowerCase();
    if (name.isEmpty) return null;
    return topics
        .where((topic) => topic.name.trim().toLowerCase() == name)
        .firstOrNull;
  }

  /// Whether the session would belong to a topic that was deleted.
  bool isTopicGone(List<Topic> topics) {
    if (isPicked) return topics.byId(_pickedId) == null;
    return topic.text.trim().isEmpty &&
        session != null &&
        topics.byId(session!.topicId) == null;
  }

  int? get _minutes {
    final value = int.tryParse(minutes.text.trim());
    return value != null && value >= 1 && value <= 24 * 60 ? value : null;
  }

  /// What is missing, or null.
  String? get problem {
    // A session whose topic was deleted can stay without one.
    if (topic.text.trim().isEmpty && session == null) {
      return 'Choose a topic, or name a new one.';
    }
    if (_minutes == null) return 'Write the minutes, from 1 to 1440.';
    return null;
  }

  /// Saves the session, with its topic when that is new and, when it is graded
  /// for the first time, a review of the topic. All in one commit.
  StudySession save(Repos repos, DateTime now) {
    assert(problem == null);
    final before = session;
    final name = topic.text.trim();
    final topics = repos.of(RecordTypes.topic);
    final known = topicIn(topics.all());
    // The id that stays, also without a topic behind it.
    final kept = _pickedId ?? (name.isEmpty ? before!.topicId : null);
    final gone = kept != null && topics.get(kept) == null;
    final shown = gone
        ? 'a deleted topic'
        : '"${known?.name ?? (kept == null ? name : topics.get(kept)!.name)}"';
    // Without a topic there is nothing to review.
    final graded = before?.grade ?? (gone ? null : grade);
    final time = '${full(_minutes!)} min of $shown';
    return repos.commit(
      before == null ? 'Logged $time' : 'Changed a session: $time',
      (batch) {
        final topicId =
            kept ?? (known ?? batch.save(Topic(id: '', name: name))).id;
        final notes = this.notes.text.trim();
        if (conflict case final conflict?) batch.settle(conflict, notes);
        final saved = batch.save(
          StudySession(
            id: before?.id ?? '',
            topicId: topicId,
            minutes: _minutes!,
            notes: notes,
            at: before?.at ?? now,
            grade: graded,
          ),
          // The settled text is in the batch already.
          base: conflict == null ? before : before?.copyWith(notes: notes),
        );
        if (graded != null && before?.grade == null) {
          batch.save(
            Review(
              id: '',
              itemId: topicId,
              kind: ItemKind.topic,
              grade: graded,
              at: now,
              method: ReviewMethod.session,
            ),
          );
        }
        return saved;
      },
    );
  }

  void clear() {
    for (final text in [topic, minutes, notes]) {
      text.clear();
    }
    grade = _pickedId = _pickedName = _pickedText = null;
  }

  void dispose() {
    for (final text in [topic, minutes, notes]) {
      text.dispose();
    }
  }
}

const gradeNames = {1: 'Again', 2: 'Hard', 3: 'Good', 4: 'Easy'};
