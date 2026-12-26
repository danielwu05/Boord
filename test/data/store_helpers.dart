import 'dart:convert';

import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';

Change set(String id, Map<String, Object?> fields) =>
    Change.set('task', id, fields);

Change del(String id) => Change.delete('task', id);

/// Everything a user could see of the records and conflicts in [store].
Map<String, Object?> dump(Store store) {
  final keys = <(String, String)>{
    for (final commit in store.history(limit: -1))
      for (final op in commit.ops) (op.type, op.id),
  }.toList()..sort((a, b) => '$a'.compareTo('$b'));
  final result = <String, Object?>{};
  for (final (type, id) in keys) {
    final record = store.get(type, id)!;
    result['$type/$id'] = record.deleted
        ? 'deleted ${jsonEncode(record.fields)}'
        : record.fields;
    assert(
      record.deleted != store.all(type).any((listed) => listed.id == id),
      'all and get disagree on $type/$id',
    );
  }
  for (final conflict in store.conflicts()) {
    result['conflict ${conflict.type}/${conflict.id}/${conflict.field}'] = [
      for (final version in conflict.versions) version.value,
    ];
  }
  return result;
}

void sync(Store a, Store b) {
  final fromA = a.commitsSince({for (final c in b.history(limit: -1)) c.id});
  final fromB = b.commitsSince({for (final c in a.history(limit: -1)) c.id});
  a.applyRemote(fromB);
  b.applyRemote(fromA);
}
