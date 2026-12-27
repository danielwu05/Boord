import 'dart:convert';
import 'dart:io';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'store_helpers.dart';

/// The tables of version 1, as released. Never change this.
const _version1 = '''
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

/// A file as version 1 made it, with the commits of [store].
void writeVersion1(String path, Store store) {
  final newPath = '$path.new';
  final copy = Store.open(newPath, clock: FakeClock(DateTime.utc(2026)))
    ..applyRemote(store.history(limit: -1))
    ..setDeviceValue('today.budget', '30');
  copy.close();
  final db = sqlite3.open(path);
  db.execute('PRAGMA journal_mode = WAL');
  db.execute(_version1);
  db.execute('PRAGMA application_id = ${0x62727264}');
  db.userVersion = 1;
  db.execute('ATTACH ? AS new', [newPath]);
  for (final table in [
    'commits',
    'device',
    'parents',
    'heads',
    'touched',
    'versions',
    'replaced',
    'records',
  ]) {
    db.execute('INSERT INTO main.$table SELECT * FROM new.$table');
  }
  db.close();
}

void main() {
  late FakeClock clock;
  late Store store;
  late Directory dir;
  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 12, 26));
    store = Store.memory(clock: clock);
    dir = Directory.systemTemp.createTempSync('borrd_history');
    addTearDown(() {
      store.close();
      dir.deleteSync(recursive: true);
    });
  });

  Commit write(String message, List<Change> changes) {
    clock.advance(const Duration(seconds: 1));
    return store.commit(message, changes)!;
  }

  Change change(String type, String id, Map<String, Object?> fields) =>
      Change.set(type, id, fields);

  List<String> messages(List<Commit> commits) => [
    for (final commit in commits) commit.message,
  ];

  group('restoring', () {
    test('settings changes only the ones that the commit changed', () {
      write('Large', [
        change('settings', 'settings', {'textSize': 130}),
      ]);
      final dark = write('Dark', [
        change('settings', 'settings', {'theme': 'dark'}),
        set('1', {'title': 'a'}),
      ]);
      write('Later', [
        change('settings', 'settings', {
          'theme': 'light',
          'textSize': 80,
          'diaryPreviews': false,
        }),
        set('1', {'title': 'b', 'due': 'x'}),
      ]);
      store.restore(dark.id);
      expect(store.get('settings', 'settings')!.fields, {
        'theme': 'dark',
        'textSize': 80,
        'diaryPreviews': false,
      });
      // Other records go back as a whole.
      expect(store.get('task', '1')!.fields, {'title': 'a'});
      expect(store.history().first.ops.map((op) => op.field).toSet(), {
        'title',
        'due',
        'theme',
      });
    });

    test('names the commit once, however often it is restored', () {
      final add = write('Add', [
        set('1', {'a': 1}),
      ]);
      for (var i = 2; i < 5; i++) {
        write('Edit', [
          set('1', {'a': i}),
        ]);
        // The first one, then what restoring it wrote, and so on.
        store.restore(i == 2 ? add.id : store.history(limit: 2).last.id);
        expect(store.history().first.message, 'Restored: Add');
      }
    });

    test('can give a record other values, if it comes back', () {
      final add = write('Add', [
        set('1', {'a': 1, 'kind': 'x'}),
        set('2', {'a': 1}),
      ]);
      final delete = write('Delete', [del('1')]);
      const instead = {
        ('task', '1'): {'kind': 'y'},
        ('task', '3'): {'kind': 'y'},
      };
      store.restoreWith(delete.id, instead: instead);
      expect(store.get('task', '1')!.deleted, isTrue);
      store.restoreWith(add.id, instead: instead);
      expect(store.get('task', '1')!.fields, {'a': 1, 'kind': 'y'});
      expect(store.get('task', '3'), isNull);
    });
  });

  group('bringing back', () {
    test('restores everything that was deleted, in one commit', () {
      write('Add', [
        for (var i = 0; i < 500; i++) set('$i', {'n': i}),
      ]);
      final before = dump(store);
      final delete = write('Delete', [for (var i = 0; i < 500; i++) del('$i')]);
      final count = store.history(limit: -1).length;
      expect(store.bringBack(delete.id), (back: 500, left: 0));
      expect(dump(store), before);
      expect(store.history(limit: -1), hasLength(count + 1));
      expect(store.history().first.message, 'Undid: Delete');
      // Again there is nothing to do.
      expect(store.bringBack(delete.id), (back: 0, left: 500));
      expect(store.history(limit: -1), hasLength(count + 1));
    });

    test('leaves alone what was changed since', () {
      write('Add', [
        for (var i = 0; i < 4; i++) set('$i', {'n': i}),
      ]);
      final delete = write('Delete', [for (var i = 0; i < 4; i++) del('$i')]);
      write('Back and edited', [
        set('0', {'n': 10}),
        set('1', {'n': 10}),
      ]);
      write('Deleted again', [del('1')]);
      // The same as before, so nothing would be lost.
      write('Back', [set('2', {})]);
      write('Deleted again', [del('2')]);
      expect(store.bringBack(delete.id), (back: 2, left: 2));
      expect(dump(store), {
        'task/0': {'n': 10},
        'task/1': startsWith('deleted'),
        'task/2': {'n': 2},
        'task/3': {'n': 3},
      });
    });

    test('leaves alone what another device edited at the same time', () {
      write('Add', [
        set('1', {'n': 1}),
        set('2', {'n': 2}),
      ]);
      final other = Store.memory(clock: clock);
      addTearDown(other.close);
      sync(store, other);
      other.commit('Edit there', [
        set('1', {'n': 100}),
      ]);
      final delete = write('Delete', [del('1'), del('2')]);
      sync(store, other);
      expect(store.bringBack(delete.id), (back: 1, left: 1));
      expect(store.get('task', '1')!.deleted, isTrue);
      expect(store.get('task', '2')!.fields, {'n': 2});
      sync(store, other);
      expect(dump(other), dump(store));
    });

    test('ignores what the commit did not delete, and settings', () {
      write('Add', [
        set('1', {'n': 1}),
        change('settings', 'settings', {'diaryPreviews': true}),
      ]);
      final delete = write('Delete', [
        del('1'),
        set('2', {'n': 2}),
        const Change.delete('settings', 'settings'),
      ]);
      write('Edit', [
        set('2', {'n': 3}),
      ]);
      expect(store.bringBack(delete.id), (back: 1, left: 0));
      expect(store.get('task', '2')!.fields, {'n': 3});
      expect(store.get('settings', 'settings')!.deleted, isTrue);
    });

    test('leaves what the same commit had made', () {
      write('Both', [
        set('1', {'a': 1}),
        const Change.delete('task', '1'),
      ]);
      final both = store.history().first;
      expect(store.bringBack(both.id), (back: 0, left: 1));
      expect(store.all('task'), isEmpty);
    });
  });

  group('pages', () {
    void fill(Store store, FakeClock clock, int count) {
      for (var i = 0; i < count; i++) {
        // Some have the same time.
        if (i % 3 == 0) clock.advance(const Duration(seconds: 1));
        store.commit('$i', [
          if (i.isEven)
            for (final id in ['a', 'b']) change('task', '$i$id', const {}),
          if (i % 3 == 0) change('goal', '$i', const {}),
          if (i.isOdd && i % 3 != 0) change('habit', '$i', const {}),
        ]);
      }
    }

    List<String> paged(Store store, Set<String> types, int size) {
      final result = <String>[];
      Commit? last;
      while (true) {
        final page = store.historyPage(types: types, after: last, limit: size);
        result.addAll(messages(page));
        if (page.length < size) return result;
        last = page.last;
      }
    }

    test('give each commit once, in the order of the history', () {
      fill(store, clock, 100);
      final other = Store.memory(clock: FakeClock(DateTime.utc(2026, 12, 26)));
      addTearDown(other.close);
      fill(other, FakeClock(DateTime.utc(2026, 12, 26)), 50);
      store.applyRemote(other.history(limit: -1));
      for (final size in [1, 7, 1000]) {
        expect(paged(store, {}, size), messages(store.history(limit: -1)));
        expect(paged(store, {'task', 'goal'}, size), [
          for (final commit in store.history(limit: -1))
            if (commit.ops.any((op) => op.type == 'task' || op.type == 'goal'))
              commit.message,
        ]);
      }
      store.rebuild();
      expect(
        paged(store, {'goal'}, 7),
        messages(store.history(type: 'goal', limit: -1)),
      );
    });

    test('of what arrived hold only that, whatever its time', () {
      final other = Store.memory(clock: FakeClock(DateTime.utc(2020)));
      addTearDown(other.close);
      write('Before', [set('1', {})]);
      final mark = store.arrivals;
      expect(store.arrivedSince(mark), isEmpty);
      other
        ..commit('Old', [set('2', {})])
        ..commit('Old goal', [change('goal', '1', {})]);
      store.applyRemote(other.history());
      write('New', [set('3', {})]);
      expect(messages(store.arrivedSince(mark)).toSet(), {
        'Old',
        'Old goal',
        'New',
      });
      expect(messages(store.arrivedSince(mark, types: {'goal'})), ['Old goal']);
      expect(
        messages(store.arrivedSince(mark, types: {'goal', 'task'})).toSet(),
        {'Old', 'Old goal', 'New'},
      );
      expect(store.arrivedSince(mark, limit: 2), hasLength(2));
      expect(store.arrivedSince(store.arrivals), isEmpty);
    });
  });

  group('a database of version 1', () {
    test('opens with all its data, and pages work', () {
      write('Add', [
        set('1', {'a': 1}),
        change('goal', '1', {'title': 'g'}),
        change('diary', 'd', {'text': 'x'}),
      ]);
      write('Edit', [
        set('1', {'a': 2}),
      ]);
      write('Delete', [const Change.delete('goal', '1')]);
      final path = '${dir.path}/old.db';
      writeVersion1(path, store);
      final before = [for (final c in store.history()) c.toJson()];

      for (var opening = 0; opening < 2; opening++) {
        final opened = Store.open(path, clock: clock);
        expect([for (final c in opened.history()) c.toJson()], before);
        expect(dump(opened), dump(store));
        expect(opened.deviceValue('today.budget'), '30');
        for (final types in [
          {'task'},
          {'goal'},
          {'task', 'diary'},
        ]) {
          expect(
            messages(opened.historyPage(types: types)),
            messages(store.historyPage(types: types)),
          );
        }
        opened.close();
      }

      // It goes on like any other.
      final opened = Store.open(path, clock: clock);
      addTearDown(opened.close);
      opened.commit('After', [
        set('1', {'a': 3}),
      ]);
      expect(messages(opened.historyPage(types: {'task'})), [
        'After',
        'Edit',
        'Add',
      ]);
      opened.rebuild();
      expect(opened.historyPage(types: {'task'}), hasLength(3));
    });

    test('lists what an old window that is still open writes', () {
      write('Add', [
        set('1', {'a': 1}),
      ]);
      final path = '${dir.path}/old.db';
      writeVersion1(path, store);
      final oldWindow = sqlite3.open(path);
      addTearDown(oldWindow.close);
      oldWindow.select('SELECT * FROM touched');
      final opened = Store.open(path, clock: clock);
      addTearDown(opened.close);
      write('Later', [
        set('2', {'a': 1}),
      ]);
      final later = store.history().first;
      // The tables that version 1 knew are all that it fills.
      oldWindow
        ..execute('BEGIN')
        ..execute('INSERT INTO commits VALUES (?, ?, ?)', [
          later.id,
          later.hlc.toString(),
          jsonEncode(later.toJson()),
        ])
        ..execute('INSERT INTO touched VALUES (?, ?, ?)', [
          'task',
          '2',
          later.id,
        ])
        ..execute('COMMIT');
      expect(messages(opened.historyPage(types: {'task'})), ['Later', 'Add']);
    });

    test('stays as it was when the upgrade fails halfway', () {
      write('Add', [
        set('1', {'a': 1}),
      ]);
      final path = '${dir.path}/old.db';
      writeVersion1(path, store);
      // A clock that is missing cannot be put in the new table.
      final db = sqlite3.open(path);
      db.execute('ALTER TABLE commits RENAME COLUMN hlc TO other');
      db.close();
      expect(
        () => Store.open(path, clock: clock),
        throwsA(isA<SqliteException>()),
      );
      final again = sqlite3.open(path);
      expect(again.userVersion, 1);
      expect(
        again.select("SELECT 1 FROM sqlite_schema WHERE name = 'typed'"),
        isEmpty,
      );
      again.execute('ALTER TABLE commits RENAME COLUMN other TO hlc');
      again.close();
      final opened = Store.open(path, clock: clock);
      expect(dump(opened), dump(store));
      opened.close();
    });
  });
}
