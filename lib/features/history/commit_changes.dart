import '../../core/hlc.dart';
import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/record.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import 'field_text.dart';

enum ChangeAction { added, changed, moved, deleted, broughtBack }

/// The value of a field before a commit.
sealed class Before {
  const Before();
}

final class KnownBefore extends Before {
  const KnownBefore(this.value);

  /// Null when there was none.
  final Object? value;
}

/// The commit that wrote it is not on this device.
final class UnknownBefore extends Before {
  const UnknownBefore();
}

class FieldChange {
  const FieldChange(this.field, this.before, this.after);

  final String field;
  final Before before;
  final Object? after;
}

/// What a commit did to one record.
class RecordChange {
  const RecordChange({
    required this.record,
    required this.action,
    required this.fields,
    required this.previous,
  });

  /// As it was after the commit, as far as that is known.
  final Record record;
  final ChangeAction action;
  final List<FieldChange> fields;

  /// The last commit before this one that touched the record.
  final Commit? previous;
}

/// What [commit] did to its first [limit] records.
List<RecordChange> changesOf(Store store, Commit commit, {int limit = 20}) {
  final records = <(String, String), List<Op>>{};
  for (final op in commit.ops) {
    (records[(op.type, op.id)] ??= []).add(op);
  }
  return [
    for (final MapEntry(key: (type, id), value: ops) in records.entries.take(
      limit,
    ))
      _change(store, commit, type, id, ops),
  ];
}

/// The type and id of each record that [commit] touched.
Set<(String, String)> recordsOf(Commit commit) => {
  for (final op in commit.ops) (op.type, op.id),
};

/// The ones that it deleted.
Set<(String, String)> deletedBy(Commit commit) => {
  for (final op in commit.ops)
    if (op.field == deletedField && op.value == true) (op.type, op.id),
};

/// These always exist: before their first change they have their defaults.
const _alwaysThere = {Settings.typeName, PageLayout.typeName};

RecordChange _change(
  Store store,
  Commit commit,
  String type,
  String id,
  List<Op> ops,
) {
  // Each operation names the versions it replaced by their clocks. Going back
  // through the record's own commits finds what they held.
  final wanted = {
    for (final op in ops)
      if (op.base.isNotEmpty) (op.base.reduce(_later), op.field),
  };
  final found = <String, Object?>{};
  Commit? previous;
  const page = 50;
  for (var offset = 0; ; offset += page) {
    final commits = store.history(
      type: type,
      id: id,
      limit: page,
      offset: offset,
    );
    for (final other in commits) {
      if (other.hlc.compareTo(commit.hlc) >= 0) continue;
      previous ??= other;
      for (final op in other.ops) {
        if (op.type == type &&
            op.id == id &&
            wanted.remove((other.hlc, op.field))) {
          found[op.field] = op.value;
        }
      }
    }
    if (commits.length < page || previous != null && wanted.isEmpty) break;
  }

  Object? deleted;
  final fields = <FieldChange>[];
  for (final op in ops) {
    if (op.field == deletedField) {
      deleted = op.value;
      continue;
    }
    fields.add(
      FieldChange(
        op.field,
        op.base.isEmpty || found.containsKey(op.field)
            ? KnownBefore(found[op.field])
            : const UnknownBefore(),
        op.value,
      ),
    );
  }
  final isNew = previous == null && ops.every((op) => op.base.isEmpty);
  final shown = _shown(type, fields);
  return RecordChange(
    record: Record(
      type: type,
      id: id,
      fields: {
        ...?store.get(type, id)?.fields,
        for (final field in fields) field.field: field.after,
      },
    ),
    action: deleted == true
        ? ChangeAction.deleted
        : isNew && !_alwaysThere.contains(type)
        ? ChangeAction.added
        : deleted == false
        ? ChangeAction.broughtBack
        : shown.isEmpty && fields.any((field) => field.field == 'order')
        ? ChangeAction.moved
        : ChangeAction.changed,
    fields: shown,
    previous: previous,
  );
}

/// Leaves out what says nothing to the user. The order of a page's blocks is
/// written along with other changes to them, and only counts on its own.
List<FieldChange> _shown(String type, List<FieldChange> fields) {
  final shown = [
    for (final field in fields)
      if (!isInternal(type, field.field)) field,
  ];
  return type == PageLayout.typeName && shown.length > 1
      ? [
          for (final field in shown)
            if (field.field != 'order') field,
        ]
      : shown;
}

Hlc _later(Hlc a, Hlc b) => a.compareTo(b) >= 0 ? a : b;
