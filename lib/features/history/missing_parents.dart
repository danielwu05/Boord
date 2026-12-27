import '../../data/models.dart';
import '../../data/record.dart';
import '../../data/store.dart';
import '../../ui/ui.dart' show full;
import 'field_text.dart';

/// Says which of [records], just restored, belong to something that is deleted
/// or was never here. Null when none do.
String? missingParents(
  Store store,
  FieldText words,
  Set<(String, String)> records,
) {
  final missing = [
    for (final (type, id) in records)
      if (store.get(type, id) case final record? when !record.deleted)
        ?_missing(store, record),
  ];
  if (missing.isEmpty) return null;
  final (kinds, id) = missing.first;
  final parent = kinds.map((kind) => store.get(kind, id)).nonNulls.firstOrNull;
  final kind = typeName(parent?.type ?? kinds.first).toLowerCase();
  final name = parent == null
      ? null
      : words.title(parent.type, parent.id, parent.fields);
  final what = name == null ? 'the $kind' : 'the $kind "$name"';
  final fate = parent == null ? 'is not on this device' : 'is deleted';
  return records.length == 1
      ? 'It belongs to $what, which $fate. Bring that back too.'
      : '${full(missing.length)} of these items belong to something that is '
            'not here, such as $what, which $fate. Bring that back too.';
}

/// The types that the parent of [record] can have, and its id, if it has one
/// that is not there.
(List<String>, String)? _missing(Store store, Record record) {
  final (types, id) = switch (record.type) {
    HabitCheck.typeName => (
      const [Habit.typeName],
      HabitCheck.fromRecord(record).habitId,
    ),
    Flashcard.typeName ||
    StudySession.typeName => (const [Topic.typeName], record.fields['topicId']),
    Task.typeName => (const [Goal.typeName], record.fields['goalId']),
    Review.typeName => (
      const [Flashcard.typeName, Topic.typeName],
      record.fields['itemId'],
    ),
    _ => (const <String>[], null),
  };
  if (id is! String || id.isEmpty) return null;
  final here = types.any((type) => store.get(type, id)?.deleted == false);
  return here ? null : (types, id);
}
