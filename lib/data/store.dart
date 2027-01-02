import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/clock.dart';
import '../core/hlc.dart';
import 'commit.dart';
import 'record.dart';
import 'store_database.dart';

part 'store_history.dart';

/// One of several texts written to the same field on different devices.
class FieldVersion {
  const FieldVersion({
    required this.value,
    required this.hlc,
    required this.commitId,
  });

  /// Null when this version cleared the field.
  final Object? value;
  final Hlc hlc;
  final String commitId;
}

/// A long text that was changed on several devices at once. Saving the field
/// settles it.
class FieldConflict {
  const FieldConflict({
    required this.type,
    required this.id,
    required this.field,
    required this.versions,
  });

  final String type;
  final String id;
  final String field;

  /// The different values, newest first. The first is the one the record shows.
  final List<FieldVersion> versions;
}

/// All user data, kept as a history of commits in one SQLite database.
///
/// Records are derived from the commits. Stores that hold the same commits
/// hold the same records, whatever order the commits came in.
class Store {
  Store._(this._db, Clock clock, String? device) {
    _db.run('INSERT OR IGNORE INTO device VALUES (?, ?)', [
      deviceIdKey,
      device ?? const Uuid().v4(),
    ]);
    _clock = HlcClock(clock, deviceValue(deviceIdKey)!);
  }

  static Store open(String path, {required Clock clock}) =>
      _start(StoreDatabase.open(path), clock, null);

  /// A store that is gone once closed. [device] sets its device id.
  static Store memory({required Clock clock, String? device}) =>
      _start(StoreDatabase.memory(), clock, device);

  static Store _start(StoreDatabase db, Clock clock, String? device) {
    try {
      return Store._(db, clock, device);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// The device value that holds [device].
  static const deviceIdKey = 'device_id';

  /// Fields whose texts are all kept when devices changed them at once.
  static const _conflictFields = [
    ('diary', 'text'),
    ('topic', 'notes'),
    ('event', 'notes'),
    ('session', 'notes'),
  ];

  final StoreDatabase _db;
  late final HlcClock _clock;
  final _changes = StreamController<Set<String>>.broadcast();
  bool _closed = false;

  /// The id of this device, made when the database was created.
  String get device => _clock.device;

  /// The types touched by each write, sent once the write is on disk.
  Stream<Set<String>> get changes => _changes.stream;

  @visibleForTesting
  int get synchronous => _db.rows('PRAGMA synchronous').single.single! as int;

  /// Writes [changes] in one step. Changes to the same record count in order.
  /// Setting fields of a deleted record brings it back.
  ///
  /// Returns null, and writes nothing, when everything already is as asked.
  /// Naming a field that has a [FieldConflict] settles the conflict, so name
  /// only the fields the user edited, and give [Change.seen] to replace only
  /// the texts the user has seen.
  ///
  /// Throws [FormatException], and writes nothing, when other devices would
  /// refuse the commit because the clock has passed the year 9999.
  Commit? commit(String message, List<Change> changes) {
    final drafts = <(String, String), _Draft>{};
    for (final change in changes) {
      _checkName(change.type);
      _checkName(change.id);
      final draft = drafts[(change.type, change.id)] ??= _Draft();
      draft.deleted = change.isDelete;
      change.fields.forEach((field, value) {
        _checkName(field);
        if (field.startsWith('_')) {
          throw ArgumentError.value(field, 'field', 'Reserved name');
        }
        draft.fields[field] = canonicalJson(value);
        if (!change.seen.containsKey(field)) {
          draft.chosen[field] = null;
        } else {
          final seen = change.seen[field];
          canonicalJson(seen); // Throws when it is not JSON.
          draft.chosen.putIfAbsent(field, () => [])?.add(seen);
        }
      });
    }
    final commit = _db.transaction(() => _write(message, drafts));
    if (commit != null) _announce([commit]);
    return commit;
  }

  /// The records of [type] that are not deleted, by id.
  List<Record> all(String type) => [
    for (final row in _db.rows(
      'SELECT id, fields FROM records WHERE type = ? AND deleted = 0 '
      'ORDER BY id',
      [type],
    ))
      Record(type: type, id: row[0]! as String, fields: _fields(row[1])),
  ];

  /// The record, also when it is deleted, or null if it never existed.
  Record? get(String type, String id) {
    final rows = _db.rows(
      'SELECT deleted, fields FROM records WHERE type = ? AND id = ?',
      [type, id],
    );
    if (rows.isEmpty) return null;
    return Record(
      type: type,
      id: id,
      fields: _fields(rows.single[1]),
      deleted: rows.single[0] == 1,
    );
  }

  /// Commits, newest first; only those that wrote to [type] and [id] if given.
  List<Commit> history({
    int limit = 100,
    int offset = 0,
    String? type,
    String? id,
  }) {
    final filters = [if (type != null) 'type = ?', if (id != null) 'id = ?'];
    final where = filters.isEmpty
        ? ''
        : 'WHERE id IN (SELECT commit_id FROM touched '
              'WHERE ${filters.join(' AND ')})';
    return [
      for (final row in _db.rows(
        'SELECT id, body FROM commits $where '
        'ORDER BY hlc DESC, id DESC LIMIT ? OFFSET ?',
        [?type, ?id, limit, offset],
      ))
        _read(row),
    ];
  }

  /// Adds commits made elsewhere, in any order. Ones already here are skipped.
  ///
  /// Throws [FormatException], and adds none of them, if any is damaged.
  void applyRemote(List<Commit> commits) {
    for (final commit in commits) {
      commit.validate();
    }
    final added = _db.transaction(() {
      final added = [
        for (final commit in commits)
          if (_insert(commit)) commit,
      ];
      _derive(added);
      return added;
    });
    _announce(added);
  }

  /// Every commit whose id is not in [knownIds], oldest first.
  List<Commit> commitsSince(Set<String> knownIds) => [
    for (final id in _commitIds())
      if (!knownIds.contains(id)) _load(id),
  ];

  int get commitCount =>
      _db.rows('SELECT count(*) FROM commits').single.single! as int;

  /// The ids of every commit, oldest first.
  List<String> commitIds() => _commitIds();

  /// The commits with [ids] that are here, oldest first.
  List<Commit> commitsWith(List<String> ids) => [
    for (final row in _db.rows(
      'SELECT id, body FROM commits WHERE id IN '
      '(SELECT value FROM json_each(?)) ORDER BY hlc, id',
      [jsonEncode(ids)],
    ))
      _read(row),
  ];

  /// The files of [vault] whose commits are all here.
  Set<String> syncedFiles(String vault) => {
    for (final row in _db.rows(
      'SELECT DISTINCT file FROM synced WHERE vault = ?',
      [vault],
    ))
      row.single! as String,
  };

  List<String> syncedIn(String vault, String file) => [
    for (final row in _db.rows(
      "SELECT commit_id FROM synced WHERE vault = ? AND file = ? "
      "AND commit_id <> ''",
      [vault, file],
    ))
      row.single! as String,
  ];

  /// Remembers that [file] of [vault] holds the commits with [ids].
  void addSyncedFile(String vault, String file, List<String> ids) =>
      _db.transaction(() {
        // Also when it is empty, the file is known.
        for (final id in ids.isEmpty ? const [''] : ids) {
          _db.run('INSERT OR IGNORE INTO synced VALUES (?, ?, ?)', [
            vault,
            file,
            id,
          ]);
        }
      });

  void forgetSyncedFile(String vault, String file) =>
      _db.run('DELETE FROM synced WHERE vault = ? AND file = ?', [vault, file]);

  /// Forgets the files of [vault] that are not in [files] any more, and every
  /// other vault.
  void keepSyncedFiles(String vault, Set<String> files) => _db.transaction(() {
    _db.run('DELETE FROM synced WHERE vault <> ?', [vault]);
    for (final file in syncedFiles(vault).difference(files)) {
      forgetSyncedFile(vault, file);
    }
  });

  /// The ids of the commits that no file of [vault] holds, oldest first.
  List<String> unsyncedIds(String vault) => [
    for (final row in _db.rows(
      'SELECT id FROM commits WHERE id NOT IN '
      '(SELECT commit_id FROM synced WHERE vault = ?) ORDER BY hlc, id',
      [vault],
    ))
      row.single! as String,
  ];

  /// The long texts that need the user to pick or join versions.
  ///
  /// A text is left out while a commit that replaced one of its versions is
  /// still missing, since the versions may turn out to be edits in a row. Its
  /// record shows the newest text and [history] has every version meanwhile.
  List<FieldConflict> conflicts() {
    final result = <FieldConflict>[];
    for (final (type, field) in _conflictFields) {
      final ids = _db.rows(
        'SELECT v.id FROM versions v '
        'JOIN records r ON r.type = v.type AND r.id = v.id '
        'WHERE v.type = ? AND v.field = ? AND r.deleted = 0 '
        'GROUP BY v.id HAVING COUNT(*) > 1 ORDER BY v.id',
        [type, field],
      );
      for (final row in ids) {
        final id = row.single! as String;
        final versions = _distinct(_versions(type, id)[field]!);
        if (versions.length > 1 && !_hasGap(type, id, field)) {
          result.add(
            FieldConflict(type: type, id: id, field: field, versions: versions),
          );
        }
      }
    }
    return result;
  }

  /// Gives every record that the commit touched the value it had right after
  /// that commit, by writing a new commit.
  ///
  /// "Right after" means with that commit and everything it was made on top
  /// of. Changes that its device had not seen yet do not count.
  ///
  /// Settings are the exception: only the ones that the commit changed go back,
  /// since all of them together are one record.
  ///
  /// Throws [ArgumentError] for an unknown commit, and [StateError] when
  /// earlier commits have not arrived, since the value is not known then.
  void restore(String commitId) => _restore(commitId);

  /// Computes every record again from the commits.
  ///
  /// Throws [FormatException], and changes nothing, if a stored commit is
  /// damaged.
  void rebuild() {
    final types = <String>{};
    void collectTypes() => types.addAll([
      for (final row in _db.rows('SELECT DISTINCT type FROM records'))
        row.single! as String,
    ]);
    _db.transaction(() {
      collectTypes();
      for (final table in StoreDatabase.derivedTables) {
        _db.run('DELETE FROM $table');
      }
      final records = <(String, String)>{};
      for (final id in _commitIds()) {
        final commit = _load(id)..validate();
        _index(commit);
        records.addAll(_recordsOf(commit));
      }
      records.forEach(_deriveRecord);
      collectTypes();
    });
    if (types.isNotEmpty) _changes.add(types);
  }

  /// A value that stays on this device.
  String? deviceValue(String key) {
    final rows = _db.rows('SELECT value FROM device WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.single.single! as String;
  }

  /// Sets a value that stays on this device; null removes it.
  void setDeviceValue(String key, String? value) {
    if (key == deviceIdKey) {
      throw ArgumentError.value(key, 'key', 'The device id never changes');
    }
    if (value == null) {
      _db.run('DELETE FROM device WHERE key = ?', [key]);
    } else {
      _db.run('INSERT OR REPLACE INTO device VALUES (?, ?)', [key, value]);
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _changes.close();
    _db.close();
  }

  void _announce(List<Commit> commits) {
    final types = {
      for (final commit in commits)
        for (final op in commit.ops) op.type,
    };
    if (types.isNotEmpty) _changes.add(types);
  }

  // Writing. Everything below runs inside a transaction when it writes.

  Commit? _write(String message, Map<(String, String), _Draft> drafts) {
    final ops = <Op>[
      for (final MapEntry(key: (type, id), value: draft) in drafts.entries)
        ..._ops(type, id, draft),
    ];
    if (ops.isEmpty) return null;

    // The newest clock comes from the database rather than from memory, since
    // another process may have written to the file.
    final newest = _db.rows('SELECT max(hlc) FROM commits').single.single;
    if (newest != null) _clock.observe(Hlc.parse(newest as String));

    final commit = Commit.create(
      parents: [
        for (final row in _db.rows('SELECT id FROM heads ORDER BY id'))
          row.single! as String,
      ],
      device: device,
      hlc: _clock.next(),
      message: message,
      ops: ops,
    )..validate();
    _insert(commit);
    _derive([commit]);
    return commit;
  }

  /// The operations that turn the current record into [draft].
  List<Op> _ops(String type, String id, _Draft draft) {
    final current = _versions(type, id);
    final wasDeleted = current[deletedField]?.last.json == 'true';
    final ops = <Op>[];
    void write(String field, String? json, List<_Version> replaced) {
      final base = [
        for (final hlc in {for (final version in replaced) version.hlc})
          Hlc.parse(hlc),
      ];
      ops.add(
        json == null
            ? Op.remove(type: type, id: id, field: field, base: base)
            : Op(
                type: type,
                id: id,
                field: field,
                value: jsonDecode(json),
                base: base,
              ),
      );
    }

    draft.fields.forEach((field, json) {
      final versions = current[field] ?? const [];
      var replaced = versions;
      var settles = false;
      if (_conflictFields.contains((type, field)) &&
          draft.chosen.containsKey(field)) {
        final seen = draft.chosen[field];
        if (seen == null) {
          settles = _distinct(versions).length > 1 && !_hasGap(type, id, field);
        } else {
          replaced = [
            for (final version in versions)
              if (seen.any((value) => _isSeen(version.json, value, wasDeleted)))
                version,
          ];
          settles = replaced.any((version) => !_sameJson(version.json, json));
        }
      }
      final now = versions.isEmpty ? null : versions.last.json;
      if (settles || !_sameJson(now, json)) write(field, json, replaced);
    });

    final isNew = current.isEmpty && ops.isEmpty;
    // A new record without fields still needs an operation to exist, and one
    // that never existed needs none to be deleted.
    if (isNew ? !draft.deleted : draft.deleted != wasDeleted) {
      write(
        deletedField,
        '${draft.deleted}',
        current[deletedField] ?? const [],
      );
    }
    return ops;
  }

  /// Stores [commit] unless it is already here. Returns whether it was new.
  bool _insert(Commit commit) {
    final known = _db.rows('SELECT 1 FROM commits WHERE id = ?', [commit.id]);
    if (known.isNotEmpty) return false;
    final body = commit.toJson()..remove('id');
    _db.run('INSERT INTO commits VALUES (?, ?, ?)', [
      commit.id,
      commit.hlc.toString(),
      canonicalJson(body),
    ]);
    _index(commit);
    return true;
  }

  /// Fills the derived tables, except `records`, from one commit. The result
  /// does not depend on the order in which commits are indexed.
  void _index(Commit commit) {
    for (final parent in commit.parents) {
      _db.run('INSERT OR IGNORE INTO parents VALUES (?, ?)', [
        commit.id,
        parent,
      ]);
      _db.run('DELETE FROM heads WHERE id = ?', [parent]);
    }
    _db.run(
      'INSERT INTO heads SELECT ?1 '
      'WHERE NOT EXISTS (SELECT 1 FROM parents WHERE parent = ?1)',
      [commit.id],
    );
    for (final (type, id) in _recordsOf(commit)) {
      _db.run('INSERT INTO touched VALUES (?, ?, ?)', [type, id, commit.id]);
    }
    final hlc = commit.hlc.toString();
    for (final op in commit.ops) {
      for (final base in op.base) {
        final version = [op.type, op.id, op.field, base.toString()];
        _db.run('INSERT OR IGNORE INTO replaced VALUES (?, ?, ?, ?)', version);
        _db.run(
          'DELETE FROM versions '
          'WHERE type = ? AND id = ? AND field = ? AND hlc = ?',
          version,
        );
      }
      _db.run(
        'INSERT INTO versions SELECT ?1, ?2, ?3, ?4, ?5, ?6 '
        'WHERE NOT EXISTS (SELECT 1 FROM replaced '
        'WHERE type = ?1 AND id = ?2 AND field = ?3 AND hlc = ?4)',
        [
          op.type,
          op.id,
          op.field,
          hlc,
          commit.id,
          op.removed ? null : canonicalJson(op.value),
        ],
      );
    }
  }

  void _derive(List<Commit> commits) =>
      {for (final commit in commits) ..._recordsOf(commit)}
          .forEach(_deriveRecord);

  /// Writes the readable record from its current versions.
  void _deriveRecord((String, String) key) {
    final (type, id) = key;
    var deleted = false;
    final fields = <String>[];
    _versions(type, id).forEach((field, versions) {
      final json = versions.last.json;
      if (field == deletedField) {
        deleted = json == 'true';
      } else if (json != null) {
        fields.add('${jsonEncode(field)}:$json');
      }
    });
    _db.run('INSERT OR REPLACE INTO records VALUES (?, ?, ?, ?)', [
      type,
      id,
      deleted ? 1 : 0,
      '{${fields.join(',')}}',
    ]);
  }

  // Reading.

  /// The current versions of every field, oldest first. The last one is the
  /// value of the field.
  Map<String, List<_Version>> _versions(String type, String id) {
    final result = <String, List<_Version>>{};
    for (final row in _db.rows(
      'SELECT field, hlc, commit_id, value FROM versions '
      'WHERE type = ? AND id = ? ORDER BY field, hlc, commit_id',
      [type, id],
    )) {
      (result[row[0]! as String] ??= []).add((
        hlc: row[1]! as String,
        commitId: row[2]! as String,
        json: row[3] as String?,
      ));
    }
    return result;
  }

  /// Whether an operation on this field was replaced but has not arrived.
  bool _hasGap(String type, String id, String field) => _db.rows(
    'SELECT 1 FROM replaced r '
    'WHERE r.type = ? AND r.id = ? AND r.field = ? AND NOT EXISTS ('
    'SELECT 1 FROM commits c JOIN touched t ON t.commit_id = c.id '
    'WHERE c.hlc = r.hlc AND t.type = r.type AND t.id = r.id) LIMIT 1',
    [type, id, field],
  ).isNotEmpty;

  /// The different values among [versions], newest first.
  static List<FieldVersion> _distinct(List<_Version> versions) {
    final result = <FieldVersion>[];
    for (final version in versions.reversed) {
      final json = version.json;
      final value = json == null ? null : jsonDecode(json);
      if (result.any((other) => jsonEquals(other.value, value))) continue;
      result.add(
        FieldVersion(
          value: value,
          hlc: Hlc.parse(version.hlc),
          commitId: version.commitId,
        ),
      );
    }
    return result;
  }

  /// Whether a stored version is what the user saw. A text that is missing,
  /// null or empty looks the same, and so does any text of a deleted record.
  static bool _isSeen(String? json, Object? seen, bool deleted) {
    if (seen == null || seen == '') {
      return deleted || json == null || json == 'null' || json == '""';
    }
    return json != null && jsonEquals(jsonDecode(json), seen);
  }

  static bool _sameJson(String? a, String? b) {
    if (a == b) return true;
    if (a == null || b == null) return false;
    return jsonEquals(jsonDecode(a), jsonDecode(b));
  }

  List<String> _commitIds() => [
    for (final row in _db.rows('SELECT id FROM commits ORDER BY hlc, id'))
      row.single! as String,
  ];

  Commit _load(String id) =>
      _read(_db.rows('SELECT id, body FROM commits WHERE id = ?', [id]).single);

  static Commit _read(List<Object?> row) => Commit.fromJson({
    ...jsonDecode(row[1]! as String) as Map<String, Object?>,
    'id': row[0],
  });

  static Map<String, Object?> _fields(Object? json) =>
      jsonDecode(json! as String) as Map<String, Object?>;

  static Set<(String, String)> _recordsOf(Commit commit) => {
    for (final op in commit.ops) (op.type, op.id),
  };

  static void _checkName(String name) {
    if (!isValidName(name)) {
      throw ArgumentError.value(name, 'name', 'Empty or malformed');
    }
  }
}

/// An operation that nothing has replaced. [json] is null when it removed the
/// field.
typedef _Version = ({String hlc, String commitId, String? json});

/// What a record should become. Fields are canonical JSON, or null to remove.
class _Draft {
  final fields = <String, String?>{};

  /// The fields that were written on purpose, which settles a conflict in them.
  /// Only versions with one of these values are replaced; null means all.
  final chosen = <String, List<Object?>?>{};
  bool deleted = false;
}
