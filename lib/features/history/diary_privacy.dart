import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/store.dart';

/// How much of the diary the history may show.
class DiaryPrivacy {
  DiaryPrivacy(this._store, {required this.locked, required this.texts});

  final Store _store;

  /// Inbox items that are known to belong to the diary.
  final _known = <String>{};

  /// Nothing about the diary may be shown, except that it changed.
  final bool locked;

  /// The user wants to see diary texts outside the diary.
  final bool texts;

  bool get showsTexts => texts && !locked;

  /// The fields of diary records that hold none of their text. Whatever a
  /// newer borrd adds counts as text.
  static const _plainFields = {'day', 'mood', 'kind'};

  /// Whether [field] of a diary record may hold its text.
  static bool isText(String field) => !_plainFields.contains(field);

  /// Whether a record belongs to the diary: an entry, or a note in the inbox
  /// that was ever meant for it or went into it. So also what was captured as
  /// a plain note and only later sorted into the diary.
  bool isDiary(String type, String id) {
    if (type == DiaryEntry.typeName) return true;
    if (type != InboxItem.typeName) return false;
    if (_known.contains(id)) return true;
    final found =
        _store.get(type, id)?.fields['kind'] == CaptureKind.diary.name ||
        _store
            .history(type: type, id: id, limit: -1)
            .any(
              (commit) => commit.ops.any(
                (op) =>
                    op.type == DiaryEntry.typeName ||
                    op.type == type &&
                        op.id == id &&
                        op.field == 'kind' &&
                        op.value == CaptureKind.diary.name,
              ),
            );
    // Only a yes is final: a no can change with the next commit.
    if (found) _known.add(id);
    return found;
  }

  bool touchesDiary(Commit commit) =>
      {for (final op in commit.ops) (op.type, op.id)}
          .any((record) => isDiary(record.$1, record.$2));

  /// The commit's message, or what may be said instead of it.
  String title(Commit commit) {
    final message = commit.message.trim();
    if (showsTexts || !touchesDiary(commit)) {
      return message.isEmpty ? 'Changed something' : message;
    }
    // Messages do not quote the diary, but they name the day.
    return locked || message.isEmpty || _quotes(message, commit)
        ? 'Changed the diary'
        : message;
  }

  /// Whether [message] holds something in quotation marks, or a text that the
  /// diary records of [commit] hold or held.
  bool _quotes(String message, Commit commit) {
    if (message.contains('"')) return true;
    bool holds(String field, Object? value) =>
        isText(field) &&
        value is String &&
        value.trim().isNotEmpty &&
        message.contains(value.trim());
    return {for (final op in commit.ops) (op.type, op.id)}.any((record) {
      final (type, id) = record;
      return isDiary(type, id) &&
          (commit.ops.any(
                (op) =>
                    op.type == type &&
                    op.id == id &&
                    op.field != deletedField &&
                    holds(op.field, op.value),
              ) ||
              (_store.get(type, id)?.fields.entries ?? const []).any(
                (field) => holds(field.key, field.value),
              ));
    });
  }

  /// What the inbox items among [records] get when they come back: they are
  /// diary notes from then on, so that the inbox hides them with the diary.
  RestoredFields asDiaryNotes(Iterable<(String, String)> records) => {
    for (final (type, id) in records)
      if (type == InboxItem.typeName && isDiary(type, id))
        (type, id): {'kind': CaptureKind.diary.name},
  };
}
