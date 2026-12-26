import 'package:sqlite3/sqlite3.dart';

/// The store's SQLite file: its tables, transactions and prepared statements.
///
/// `commits` and `device` hold the only data that cannot be recomputed. The
/// other tables are derived from the commit bodies.
class StoreDatabase {
  StoreDatabase._(this._db);

  factory StoreDatabase.open(String path) => _setUp(sqlite3.open(path));

  factory StoreDatabase.memory() => _setUp(sqlite3.openInMemory());

  static StoreDatabase _setUp(Database db) {
    try {
      db.execute('PRAGMA busy_timeout = 5000');
      _checkVersion(db);
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = FULL');
      final store = StoreDatabase._(db);
      store.transaction(() {
        // Read again: another process may have made the tables meanwhile.
        if (_checkVersion(db) == 0) {
          db.execute(_schema);
          db.userVersion = _version;
        }
      });
      return store;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// Refuses files that borrd did not make or that a later borrd made, before
  /// anything is written to them.
  static int _checkVersion(Database db) {
    final version = db.userVersion;
    if (version > _version || version < 0) {
      throw const FormatException('Made by a newer version of borrd');
    }
    if (version == 0 &&
        db.select('SELECT 1 FROM sqlite_schema LIMIT 1').isNotEmpty) {
      throw const FormatException('Not a borrd database');
    }
    return version;
  }

  static const _version = 1;

  static const _schema = '''
    CREATE TABLE commits(
      id TEXT NOT NULL PRIMARY KEY,
      hlc TEXT NOT NULL,
      body TEXT NOT NULL
    );
    CREATE INDEX commits_by_hlc ON commits(hlc, id);

    -- Values of this device only. Never part of a commit.
    CREATE TABLE device(
      key TEXT NOT NULL PRIMARY KEY,
      value TEXT NOT NULL
    ) WITHOUT ROWID;

    -- Derived from here on.
    CREATE TABLE parents(
      child TEXT NOT NULL,
      parent TEXT NOT NULL,
      PRIMARY KEY(child, parent)
    ) WITHOUT ROWID;
    CREATE INDEX parents_by_parent ON parents(parent);

    -- Commits that no other commit has as parent.
    CREATE TABLE heads(id TEXT NOT NULL PRIMARY KEY) WITHOUT ROWID;

    -- Which commits wrote to which record.
    CREATE TABLE touched(
      type TEXT NOT NULL,
      id TEXT NOT NULL,
      commit_id TEXT NOT NULL,
      PRIMARY KEY(type, id, commit_id)
    ) WITHOUT ROWID;

    -- Operations that no other operation has replaced. The value is JSON, or
    -- NULL when the operation removed the field.
    CREATE TABLE versions(
      type TEXT NOT NULL,
      id TEXT NOT NULL,
      field TEXT NOT NULL,
      hlc TEXT NOT NULL,
      commit_id TEXT NOT NULL,
      value TEXT,
      PRIMARY KEY(type, id, field, hlc, commit_id)
    ) WITHOUT ROWID;

    -- Every version named as replaced, also before it has arrived.
    CREATE TABLE replaced(
      type TEXT NOT NULL,
      id TEXT NOT NULL,
      field TEXT NOT NULL,
      hlc TEXT NOT NULL,
      PRIMARY KEY(type, id, field, hlc)
    ) WITHOUT ROWID;

    CREATE TABLE records(
      type TEXT NOT NULL,
      id TEXT NOT NULL,
      deleted INTEGER NOT NULL,
      fields TEXT NOT NULL,
      PRIMARY KEY(type, id)
    ) WITHOUT ROWID;
  ''';

  static const derivedTables = [
    'parents',
    'heads',
    'touched',
    'versions',
    'replaced',
    'records',
  ];

  final Database _db;
  final _statements = <String, PreparedStatement>{};

  PreparedStatement _prepared(String sql) =>
      _statements[sql] ??= _db.prepare(sql, persistent: true);

  void run(String sql, [List<Object?> values = const []]) =>
      _prepared(sql).execute(values);

  /// The rows, each as a list of columns.
  List<List<Object?>> rows(String sql, [List<Object?> values = const []]) =>
      _prepared(sql).select(values).rows;

  /// Runs [body] so that either all of its writes happen or none.
  T transaction<T>(T Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      // SQLite has already rolled back after some errors, such as a full disk.
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() {
    for (final statement in _statements.values) {
      statement.close();
    }
    _statements.clear();
    _db.close();
  }
}
