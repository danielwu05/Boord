import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../ui/ui.dart' show full;

/// What is typed in the form for a new session. It is kept while the app runs,
/// so that nothing is lost on a look at another page.
final sessionDraftProvider = Provider<SessionDraft>((ref) {
  final draft = SessionDraft();
  ref.onDispose(draft.dispose);
  return draft;
});

/// What a session form holds, for a new session or for [session].
class SessionDraft {
  SessionDraft();

  /// With a [conflict] in the notes, all versions are put in the text, for the
  /// user to keep what they want.
  SessionDraft.of(StudySession this.session, Topic? topic, {this.conflict}) {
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

  /// Tells topics with the same name apart.
  String? _pickedId;

  Object _start = ('', '', '', null);
  Object get _typed => (topic.text, minutes.text, notes.text, grade);
  bool get isChanged => _typed != _start;

  void pick(Topic picked) {
    _pickedId = picked.id;
    topic.text = picked.name;
  }

  /// The topic that is named, or null when there is none like it.
  Topic? topicIn(List<Topic> topics) {
    final name = topic.text.trim().toLowerCase();
    if (name.isEmpty) return null;
    bool named(Topic topic) => topic.name.trim().toLowerCase() == name;
    final picked = topics.byId(_pickedId);
    if (picked != null && named(picked)) return picked;
    return topics.where(named).firstOrNull;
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
    final known = topicIn(repos.of(RecordTypes.topic).all());
    final about = name.isEmpty ? 'a deleted topic' : '"${known?.name ?? name}"';
    final time = '${full(_minutes!)} min of $about';
    return repos.commit(
      before == null ? 'Logged $time' : 'Changed a session: $time',
      (batch) {
        final topicId = name.isEmpty
            ? before!.topicId
            : (known ?? batch.save(Topic(id: '', name: name))).id;
        final notes = this.notes.text.trim();
        if (conflict case final conflict?) batch.settle(conflict, notes);
        final saved = batch.save(
          StudySession(
            id: before?.id ?? '',
            topicId: topicId,
            minutes: _minutes!,
            notes: notes,
            at: before?.at ?? now,
            grade: grade,
          ),
          // The settled text is in the batch already.
          base: conflict == null ? before : before?.copyWith(notes: notes),
        );
        if (grade != null && before?.grade == null) {
          batch.save(
            Review(
              id: '',
              itemId: topicId,
              kind: ItemKind.topic,
              grade: grade!,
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
    grade = _pickedId = null;
  }

  void dispose() {
    for (final text in [topic, minutes, notes]) {
      text.dispose();
    }
  }
}

const gradeNames = {1: 'Again', 2: 'Hard', 3: 'Good', 4: 'Easy'};
