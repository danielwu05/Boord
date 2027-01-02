import 'dart:io';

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
    final store = StoreDatabase._(db);
    try {
      db.execute('PRAGMA busy_timeout = 5000');
      // Closing the last connection to a file normally moves its WAL into it.
      // That must not happen to a file that turns out not to be ours.
      db.config.setIntConfig(_noCheckpointOnClose, 1);
      _retryWhileBusy(() {
        store._isEmpty();
        db.execute('PRAGMA journal_mode = WAL');
        db.execute('PRAGMA synchronous = FULL');
        store.transaction(() {
          // Look again: another instance may have made the tables meanwhile.
          if (store._isEmpty()) {
            db.execute(_schema);
            db.execute(_typed);
            db.execute('PRAGMA application_id = $_applicationId');
            db.userVersion = _version;
          } else if (db.userVersion == 1) {
            db.execute(_typed);
            db.execute(
              'INSERT INTO typed SELECT DISTINCT t.type, c.hlc, c.id '
              'FROM touched t JOIN commits c ON c.id = t.commit_id',
            );
            db.userVersion = _version;
          }
          // Without a new version, so that an older borrd still opens the file.
          db.execute(_synced);
        });
      });
      db.config.setIntConfig(_noCheckpointOnClose, 0);
      return store;
    } catch (_) {
      // Also ends the prepared statements, which would keep the file open.
      store.close();
      rethrow;
    }
  }

  /// Runs [body] again while another instance holds the file, for about five
  /// seconds. SQLite's own busy timeout is not enough: it does not cover the
  /// switch to WAL, and while instances open and close the file at once other
  /// statements can also report busy without waiting it out. [body] must be
  /// safe to repeat.
  static T _retryWhileBusy<T>(T Function() body) {
    final waited = Stopwatch()..start();
    while (true) {
      try {
        return body();
      } on SqliteException catch (e) {
        if (e.resultCode != SqlError.SQLITE_BUSY ||
            waited.elapsed > const Duration(seconds: 5)) {
          rethrow;
        }
        sleep(const Duration(milliseconds: 5));
      }
    }
  }

  /// Whether this is a new, empty database rather than one of borrd's.
  ///
  /// Throws [FormatException] for files that borrd did not make or that a
  /// later borrd made. Writes nothing.
  bool _isEmpty() {
    // One statement, so one consistent view of the file.
    final [application as int, version as int, tables as int] = rows(
      'SELECT application_id, user_version, '
      '(SELECT count(*) FROM sqlite_schema) '
      'FROM pragma_application_id, pragma_user_version',
    ).single;
    if (application == 0 && version == 0 && tables == 0) return true;
    if (application != _applicationId || version < 1) {
      throw const FormatException('Not a borrd database');
    }
    if (version > _version) {
      throw const FormatException('Made by a newer version of borrd');
    }
    return false;
  }

  /// SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE, which the package does not name.
  static const _noCheckpointOnClose = 1006;

  /// "brrd" in ASCII. Marks the file as borrd's.
  static const _applicationId = 0x62727264;

  /// 2 added the table `typed`.
  static const _version = 2;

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

  /// The commits that touched a type, in the order of the history. Derived.
  ///
  /// The database fills it by itself, so that a window of an older borrd that
  /// was open during the upgrade does so too.
  static const _typed = '''
    CREATE TABLE typed(
      type TEXT NOT NULL,
      hlc TEXT NOT NULL,
      commit_id TEXT NOT NULL,
      PRIMARY KEY(type, hlc, commit_id)
    ) WITHOUT ROWID;
    CREATE TRIGGER touched_typed AFTER INSERT ON touched BEGIN
      INSERT OR IGNORE INTO typed
        SELECT new.type, hlc, id FROM commits WHERE id = new.commit_id;
    END;
  ''';

  /// Which file of a sync holds which commit. Of this device only.
  static const _synced = '''
    CREATE TABLE IF NOT EXISTS synced(
      vault TEXT NOT NULL,
      file TEXT NOT NULL,
      commit_id TEXT NOT NULL,
      PRIMARY KEY(vault, file, commit_id)
    ) WITHOUT ROWID;
  ''';

  static const derivedTables = [
    'parents',
    'heads',
    'touched',
    'typed',
    'versions',
    'replaced',
    'records',
  ];

  final Database _db;
  final _statements = <String, PreparedStatement>{};

  PreparedStatement _prepared(String sql) =>
      _statements[sql] ??= _db.prepare(sql, persistent: true);

  void run(String sql, [List<Object?> values = const []]) =>
      _whenFree(() => _prepared(sql).execute(values));

  /// The rows, each as a list of columns.
  List<List<Object?>> rows(String sql, [List<Object?> values = const []]) =>
      _whenFree(() => _prepared(sql).select(values).rows);

  /// Runs one statement. A transaction already holds the file, and part of it
  /// must not be repeated.
  ///
  /// Its errors leave out the statement and its values. Screens show errors,
  /// and the values can be private, such as the text of the diary.
  T _whenFree<T>(T Function() statement) {
    try {
      return _db.autocommit ? _retryWhileBusy(statement) : statement();
    } on SqliteException catch (e, stack) {
      Error.throwWithStackTrace(
        SqliteException(
          extendedResultCode: e.extendedResultCode,
          message: e.message,
          explanation: e.explanation,
          operation: e.operation,
        ),
        stack,
      );
    }
  }

  /// Runs [body] so that either all of its writes happen or none.
  T transaction<T>(T Function() body) {
    _retryWhileBusy(() => _db.execute('BEGIN IMMEDIATE'));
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
