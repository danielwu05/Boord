import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart';

import 'mail_server.dart';

/// Replaced when the app starts, by one in a file.
final mailCacheProvider = Provider<MailCache>((ref) {
  final cache = MailCache.memory();
  ref.onDispose(cache.close);
  return cache;
});

/// An email of an account on this device.
@immutable
class MailItem {
  const MailItem({required this.account, required this.head, this.foundAt});

  final String account;
  final MailHead head;

  /// When it came in while borrd knew the account already. Null for what was
  /// there before.
  final DateTime? foundAt;

  /// Its name on this device.
  String get key => '$account/${head.uid}';

  /// See `MailMark.id`.
  String get markId => sha256
      .convert(
        utf8.encode(
          head.messageId.isNotEmpty
              ? head.messageId
              : '${head.address} ${head.at.toUtc()} ${head.subject}',
        ),
      )
      .toString()
      .substring(0, 32);

  MailItem withFlags({bool? seen, bool? flagged}) => MailItem(
    account: account,
    foundAt: foundAt,
    head: MailHead(
      uid: head.uid,
      at: head.at,
      messageId: head.messageId,
      sender: head.sender,
      address: head.address,
      to: head.to,
      subject: head.subject,
      hasFiles: head.hasFiles,
      seen: seen ?? head.seen,
      flagged: flagged ?? head.flagged,
    ),
  );
}

/// The mail this device has, for reading it without the internet. It is no part
/// of the store: it is neither synced nor backed up, and can be fetched again.
class MailCache {
  MailCache._(this._db) {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS box(
        account TEXT NOT NULL PRIMARY KEY,
        validity INTEGER NOT NULL
      ) WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS mail(
        account TEXT NOT NULL,
        uid INTEGER NOT NULL,
        at INTEGER NOT NULL,
        found INTEGER,
        message_id TEXT NOT NULL,
        sender TEXT NOT NULL,
        address TEXT NOT NULL,
        recipients TEXT NOT NULL,
        subject TEXT NOT NULL,
        seen INTEGER NOT NULL,
        flagged INTEGER NOT NULL,
        files INTEGER NOT NULL,
        PRIMARY KEY(account, uid)
      ) WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS content(
        account TEXT NOT NULL,
        uid INTEGER NOT NULL,
        raw BLOB NOT NULL,
        PRIMARY KEY(account, uid)
      );
    ''');
  }

  factory MailCache.memory() => MailCache._(sqlite3.openInMemory());

  /// Starts over when the file at [path] cannot be used.
  factory MailCache.open(String path) {
    Database? db;
    try {
      db = sqlite3.open(path)
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA secure_delete = ON');
      return MailCache._(db);
    } catch (_) {
      db?.close();
      return MailCache.memory();
    }
  }

  final Database _db;

  void close() => _db.close();

  void _all(void Function() work) {
    _db.execute('BEGIN');
    try {
      work();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  int? validity(String account) =>
      _db.select('SELECT validity FROM box WHERE account = ?', [
            account,
          ]).firstOrNull?['validity']
          as int?;

  /// The newest first.
  List<MailItem> items() => [
    for (final row in _db.select(
      'SELECT * FROM mail ORDER BY at DESC, account, uid DESC',
    ))
      MailItem(
        account: row['account'] as String,
        foundAt: switch (row['found']) {
          final int found => DateTime.fromMillisecondsSinceEpoch(
            found,
            isUtc: true,
          ),
          _ => null,
        },
        head: MailHead(
          uid: row['uid'] as int,
          at: DateTime.fromMillisecondsSinceEpoch(
            row['at'] as int,
            isUtc: true,
          ),
          messageId: row['message_id'] as String,
          sender: row['sender'] as String,
          address: row['address'] as String,
          to: row['recipients'] as String,
          subject: row['subject'] as String,
          seen: row['seen'] == 1,
          flagged: row['flagged'] == 1,
          hasFiles: row['files'] == 1,
        ),
      ),
  ];

  /// Takes over what a server said, [now]. What it did not mention is gone.
  void update(String account, MailNews news, DateTime now) => _all(() {
    if (news.isFresh) _forget(account);
    _db.execute('INSERT OR REPLACE INTO box VALUES (?, ?)', [
      account,
      news.validity,
    ]);
    if (!news.isFresh) {
      for (final row in _db.select(
        'SELECT uid, seen, flagged FROM mail WHERE account = ?',
        [account],
      )) {
        final uid = row['uid'] as int;
        switch (news.flags[uid]) {
          case null:
            _remove(account, uid);
          case (final seen, final flagged)
              when (seen ? 1 : 0) != row['seen'] ||
                  (flagged ? 1 : 0) != row['flagged']:
            _mark(account, uid, seen, flagged);
          default:
        }
      }
    }
    _add(account, news.added, news.isFresh ? null : now);
  });

  void addOlder(String account, List<MailHead> heads) =>
      _all(() => _add(account, heads, null));

  void _add(String account, List<MailHead> heads, DateTime? found) {
    final insert = _db.prepare(
      'INSERT OR REPLACE INTO mail VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    );
    try {
      for (final head in heads) {
        insert.execute([
          account,
          head.uid,
          head.at.millisecondsSinceEpoch,
          found?.millisecondsSinceEpoch,
          head.messageId,
          head.sender,
          head.address,
          head.to,
          head.subject,
          head.seen ? 1 : 0,
          head.flagged ? 1 : 0,
          head.hasFiles ? 1 : 0,
        ]);
      }
    } finally {
      insert.close();
    }
  }

  void _mark(String account, int uid, bool seen, bool flagged) => _db.execute(
    'UPDATE mail SET seen = ?, flagged = ? WHERE account = ? AND uid = ?',
    [seen ? 1 : 0, flagged ? 1 : 0, account, uid],
  );

  void mark(MailItem item) =>
      _mark(item.account, item.head.uid, item.head.seen, item.head.flagged);

  void _remove(String account, int uid) {
    for (final table in ['mail', 'content']) {
      _db.execute('DELETE FROM $table WHERE account = ? AND uid = ?', [
        account,
        uid,
      ]);
    }
  }

  void remove(MailItem item) =>
      _all(() => _remove(item.account, item.head.uid));

  void _forget(String account) {
    for (final table in ['mail', 'content', 'box']) {
      _db.execute('DELETE FROM $table WHERE account = ?', [account]);
    }
  }

  /// Removes everything of accounts other than [accounts].
  void keepOnly(Set<String> accounts) {
    for (final row in _db.select(
      'SELECT account FROM box UNION SELECT account FROM mail',
    )) {
      final account = row['account'] as String;
      if (!accounts.contains(account)) _all(() => _forget(account));
    }
  }

  Uint8List? content(MailItem item) =>
      _db.select('SELECT raw FROM content WHERE account = ? AND uid = ?', [
            item.account,
            item.head.uid,
          ]).firstOrNull?['raw']
          as Uint8List?;

  void keepContent(MailItem item, Uint8List raw) => _db.execute(
    'INSERT OR REPLACE INTO content VALUES (?, ?, ?)',
    [item.account, item.head.uid, raw],
  );
}
