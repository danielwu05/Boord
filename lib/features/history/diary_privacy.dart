import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/store.dart';

/// How much of the diary the history may show.
class DiaryPrivacy {
  const DiaryPrivacy(this._store, {required this.locked, required this.texts});

  final Store _store;

  /// Nothing about the diary may be shown, except that it changed.
  final bool locked;

  /// The user wants to see diary texts outside the diary.
  final bool texts;

  bool get showsTexts => texts && !locked;

  /// Whether a record belongs to the diary: an entry, or a note in the inbox
  /// that is meant for it.
  bool isDiary(String type, String id, [Commit? commit]) {
    if (type == DiaryEntry.typeName) return true;
    if (type != InboxItem.typeName) return false;
    bool meant(Object? kind) => kind == CaptureKind.diary.name;
    if (meant(_store.get(type, id)?.fields['kind'])) return true;
    return commit != null &&
        commit.ops.any(
          (op) =>
              op.type == type &&
              op.id == id &&
              op.field == 'kind' &&
              meant(op.value),
        );
  }

  bool touchesDiary(Commit commit) =>
      {for (final op in commit.ops) (op.type, op.id)}
          .any((record) => isDiary(record.$1, record.$2, commit));

  /// The commit's message, or what may be said instead of it.
  String title(Commit commit) {
    final message = commit.message.trim();
    if (showsTexts || !touchesDiary(commit)) {
      return message.isEmpty ? 'Changed something' : message;
    }
    // Messages do not quote the diary, but they name the day.
    final quotes = commit.ops.any(
      (op) =>
          op.field == 'text' &&
          op.value is String &&
          (op.value! as String).trim().isNotEmpty &&
          message.contains((op.value! as String).trim()),
    );
    return locked || quotes || message.isEmpty ? 'Changed the diary' : message;
  }
}
