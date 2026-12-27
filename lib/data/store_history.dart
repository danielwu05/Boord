part of 'store.dart';

/// Values that some records get instead of the restored ones, by type and id.
typedef RestoredFields = Map<(String, String), Map<String, Object?>>;

/// Reading and restoring the history, beyond the basics in [Store].
extension StoreHistory on Store {
  /// [Store.restore], but the records in [instead] get those values if they
  /// exist afterwards.
  void restoreWith(String commitId, {required RestoredFields instead}) =>
      _restore(commitId, instead: instead);

  void _restore(String commitId, {RestoredFields instead = const {}}) {
    final commit = _db.transaction(() {
      final past = _pastOf(commitId);
      final target = _load(commitId);
      final drafts = <(String, String), _Draft>{};
      for (final op in target.ops) {
        final draft = drafts[(op.type, op.id)] ??= _draftAt(
          op.type,
          op.id,
          past,
        );
        draft.chosen[op.field] = null;
      }
      _replace(drafts, instead);
      return _write('Restored: ${target.message}', drafts);
    });
    if (commit != null) _announce([commit]);
  }

  /// The ids of [commitId] and of everything it was made on top of.
  Set<String> _pastOf(String commitId) {
    final past = <String>{};
    for (final row in _db.rows(
      'WITH RECURSIVE past(id) AS ('
      'VALUES(?) UNION '
      'SELECT p.parent FROM parents p JOIN past ON p.child = past.id) '
      'SELECT past.id, c.id IS NULL FROM past '
      'LEFT JOIN commits c ON c.id = past.id',
      [commitId],
    )) {
      if (row[1] == 1) {
        if (row[0] == commitId) {
          throw ArgumentError.value(commitId, 'commitId', 'Unknown commit');
        }
        throw StateError('Commits before $commitId have not arrived yet');
      }
      past.add(row[0]! as String);
    }
    return past;
  }

  static void _replace(
    Map<(String, String), _Draft> drafts,
    RestoredFields instead,
  ) => instead.forEach((record, fields) {
    final draft = drafts[record];
    if (draft == null || draft.deleted) return;
    fields.forEach(
      (field, value) => draft.fields[field] = canonicalJson(value),
    );
  });
}
