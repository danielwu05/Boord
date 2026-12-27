import '../../data/commit.dart';
import '../../data/models/model.dart';
import '../../data/record.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import 'field_text.dart';

/// What restoring [commit] does to the settings: a line for each one that
/// changes, and a warning when diary text will show again. Empty when no
/// setting changes.
List<String> settingsRestored(Store store, FieldText words, Commit commit) {
  const type = Settings.typeName, id = Settings.recordId;
  final record = store.get(type, id);
  final now = record == null || record.deleted
      ? const <String, Object?>{}
      : record.fields;
  final then = {
    ...now,
    for (final op in commit.ops)
      if (op.type == type && op.id == id && op.field != deletedField)
        op.field: op.value,
  };
  // As the app reads them, with defaults for what is missing.
  Map<String, Object?> read(Map<String, Object?> fields) => {
    ...fields,
    ...Settings.fromRecord(Record(type: type, id: id, fields: fields))
        .toFields(),
  };
  final before = read(now), after = read(then);
  String word(String field, Object? value) =>
      words.value(type, field, value) ?? 'nothing';
  return [
    for (final MapEntry(key: field, :value) in after.entries)
      if (!sameJson(before[field], value))
        '${fieldName(field)}: now ${word(field, before[field])}, '
            'after that ${word(field, value)}.',
    if (after['diaryPreviews'] == true && before['diaryPreviews'] != true)
      'This turns diary text in previews on: Today, search and the history '
          'will show what you wrote.',
  ];
}
