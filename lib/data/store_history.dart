part of 'store.dart';

/// Values that some records get instead of the restored ones, by type and id.
typedef RestoredFields = Map<(String, String), Map<String, Object?>>;

/// Reading and restoring the history, beyond the basics in [Store].
extension StoreHistory on Store {
  /// The next [limit] commits after [after], newest first; the newest ones
  /// when it is null. Only those that touched one of [types], unless that is
  /// empty. Fast however many commits there are.
  List<Commit> historyPage({
    Set<String> types = const {},
    Commit? after,
    int limit = 100,
  }) {
    // Clocks are digits, which come before the tilde.
    final from = [after?.hlc.toString() ?? '~', after?.id ?? ''];
    final rows = types.isEmpty
        ? _db.rows(
            'SELECT id, body FROM commits WHERE (hlc, id) < (?, ?) '
            'ORDER BY hlc DESC, id DESC LIMIT ?',
            [...from, limit],
          )
        : _db.rows(
            'SELECT id, body FROM commits WHERE id IN (${[for (final _ in types) 'SELECT commit_id FROM ('
                  'SELECT commit_id FROM typed '
                  'WHERE type = ? AND (hlc, commit_id) < (?, ?) '
                  'ORDER BY hlc DESC, commit_id DESC LIMIT ?)'].join(' UNION ')}) '
            // The plus keeps SQLite from going through all commits in order.
            'ORDER BY +hlc DESC, id DESC LIMIT ?',
            [
              for (final type in types) ...[type, ...from, limit],
              limit,
            ],
          );
    return [for (final row in rows) Store._read(row)];
  }

  /// Marks this moment for [arrivedSince].
  int get arrivals =>
      _db.rows('SELECT coalesce(max(rowid), 0) FROM commits').single.single!
          as int;

  /// At most [limit] of the commits stored since [arrivals] gave [mark], in no
  /// order that matters. Those from other devices can have any time.
  List<Commit> arrivedSince(
    int mark, {
    Set<String> types = const {},
    int limit = 100,
  }) => [
    // Commits are never removed, so later ones have higher row ids.
    for (final row in _db.rows(
      'SELECT id, body FROM commits c WHERE rowid > ? '
      '${types.isEmpty ? '' : 'AND EXISTS (SELECT 1 FROM typed '
                'WHERE type IN (${List.filled(types.length, '?').join(', ')}) '
                'AND hlc = c.hlc AND commit_id = c.id) '}'
      'ORDER BY rowid LIMIT ?',
      [mark, ...types, limit],
    ))
      Store._read(row),
  ];

  /// [Store.restore], but the records in [instead] get those values if they
  /// exist afterwards.
  void restoreWith(String commitId, {required RestoredFields instead}) =>
      _restore(commitId, instead: instead);

  /// Brings back, in one commit, what the commit deleted, as it was just before
  /// that. Records that are here again, or that were changed since, are left
  /// alone. Settings are never brought back.
  ///
  /// Returns how many came back and how many were left. Throws like
  /// [Store.restore].
  ({int back, int left}) bringBack(
    String commitId, {
    RestoredFields instead = const {},
  }) {
    var back = 0, left = 0;
    final commit = _db.transaction(() {
      final past = _pastOf(commitId);
      final target = _load(commitId);
      final deleted = {
        for (final op in target.ops)
          if (op.field == deletedField &&
              op.value == true &&
              op.type != _settingsType)
            (op.type, op.id),
      };
      final after = _draftsAt(deleted, past);
      final before = _draftsAt(deleted, past.difference({commitId}));
      final drafts = <(String, String), _Draft>{};
      for (final record in deleted) {
        final (type, id) = record;
        final now = get(type, id);
        final draft = before[record]!;
        // The commit may also have made what it deleted. Nothing was here then.
        final wasHere =
            !draft.deleted && draft.fields.values.any((json) => json != null);
        if (now != null &&
            now.deleted &&
            wasHere &&
            _holds(now, after[record]!)) {
          drafts[record] = draft;
        }
      }
      back = drafts.length;
      left = deleted.length - back;
      _replace(drafts, instead);
      return _write('Undid: ${target.message}', drafts);
    });
    if (commit != null) _announce([commit]);
    return (back: back, left: left);
  }

  /// All settings are one record, so it is restored field by field.
  static const _settingsType = 'settings';

  static const _restored = 'Restored: ';

  void _restore(String commitId, {RestoredFields instead = const {}}) {
    final commit = _db.transaction(() {
      final past = _pastOf(commitId);
      final target = _load(commitId);
      final drafts = _draftsAt({
        for (final op in target.ops)
          if (op.type != _settingsType) (op.type, op.id),
      }, past);
      for (final op in target.ops) {
        final record = (op.type, op.id);
        if (op.type == _settingsType) {
          final draft = drafts[record] ??= _Draft();
          if (op.field == deletedField) {
            draft.deleted = op.value == true;
          } else {
            draft.fields[op.field] = op.removed
                ? null
                : canonicalJson(op.value);
          }
        }
        drafts[record]!.chosen[op.field] = null;
      }
      _replace(drafts, instead);
      var message = target.message;
      while (message.startsWith(_restored)) {
        message = message.substring(_restored.length);
      }
      return _write('$_restored$message', drafts);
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

  /// The [records] as the commits in [past] left them, as drafts that also
  /// remove the fields they have gained since.
  Map<(String, String), _Draft> _draftsAt(
    Set<(String, String)> records,
    Set<String> past,
  ) {
    // Each commit is read once, since one can have touched thousands of them.
    final commitIds = {
      for (final (type, id) in records)
        for (final row in _db.rows(
          'SELECT commit_id FROM touched WHERE type = ? AND id = ?',
          [type, id],
        ))
          if (past.contains(row.single)) row.single! as String,
    };
    final newest = <(String, String), Map<String, (Hlc, String, Op)>>{};
    for (final commitId in commitIds) {
      final commit = _load(commitId);
      for (final op in commit.ops) {
        final record = (op.type, op.id);
        if (!records.contains(record)) continue;
        final fields = newest[record] ??= {};
        // An operation is later than all it replaces, so the latest one is
        // the current one.
        final other = fields[op.field];
        final order = other == null ? 1 : commit.hlc.compareTo(other.$1);
        if (order > 0 || order == 0 && commitId.compareTo(other!.$2) > 0) {
          fields[op.field] = (commit.hlc, commitId, op);
        }
      }
    }
    return {
      for (final record in records)
        record: _draftOf(record, newest[record] ?? const {}),
    };
  }

  _Draft _draftOf(
    (String, String) record,
    Map<String, (Hlc, String, Op)> newest,
  ) {
    final draft = _Draft();
    for (final field in _versions(record.$1, record.$2).keys) {
      draft.fields[field] = null;
    }
    newest.forEach((field, version) {
      final op = version.$3;
      draft.fields[field] = op.removed ? null : canonicalJson(op.value);
    });
    draft.deleted = draft.fields.remove(deletedField) == 'true';
    return draft;
  }

  /// Whether [record] has the fields of [draft].
  static bool _holds(Record record, _Draft draft) => draft.fields.entries.every(
    (field) => Store._sameJson(
      field.value,
      record.fields.containsKey(field.key)
          ? canonicalJson(record.fields[field.key])
          : null,
    ),
  );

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
