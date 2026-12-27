import 'dart:convert';
import 'dart:io';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/hlc.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'store_helpers.dart';

void main() {
  late FakeClock clock;
  setUp(() => clock = FakeClock(DateTime.utc(2026, 12, 26, 9)));

  Store memory([String? device]) {
    final store = Store.memory(clock: clock, device: device);
    addTearDown(store.close);
    return store;
  }

  String tempPath() {
    final dir = Directory.systemTemp.createTempSync('borrd_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    return '${dir.path}/borrd.db';
  }

  group('commit', () {
    test('writes fields that can be read back', () {
      final store = memory();
      final commit = store.commit('Add task', [
        const Change.set('task', '1', {
          'title': 'Read',
          'done': false,
          'tags': ['a'],
        }),
      ])!;
      commit.validate();
      expect(commit.device, store.device);
      final record = store.get('task', '1')!;
      expect((record.type, record.id, record.deleted), ('task', '1', false));
      expect(record.fields, {
        'title': 'Read',
        'done': false,
        'tags': ['a'],
      });
      expect(store.all('task').single.fields, record.fields);
      expect(store.all('other'), isEmpty);
      expect(store.get('task', '2'), isNull);
    });

    test('keeps the fields a change does not name', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1, 'b': 2}),
      ]);
      store.commit('Edit', [
        set('1', {'b': 3, 'c': null}),
      ]);
      expect(store.get('task', '1')!.fields, {'a': 1, 'b': 3, 'c': null});
    });

    test('returns null and writes nothing when nothing changes', () {
      final store = memory();
      expect(store.commit('Nothing', []), isNull);
      expect(store.commit('Nothing', [del('1')]), isNull);
      store.commit('Add', [
        set('1', {
          'a': 1,
          'm': {
            'x': 1,
            'y': [1, null],
          },
        }),
      ]);
      expect(
        store.commit('Same', [
          set('1', {
            'm': {
              'y': [1.0, null],
              'x': 1,
            },
          }),
          set('1', {'a': 5}),
          set('1', {'a': 1}),
        ]),
        isNull,
      );
      expect(store.commit('Same', [set('1', {})]), isNull);
      expect(store.history(), hasLength(1));
    });

    test('writes only the fields that changed', () {
      final store = memory();
      final first = store.commit('Add', [
        set('1', {'a': 1, 'b': 2}),
      ])!;
      final second = store.commit('Edit', [
        set('1', {'a': 1, 'b': 3}),
      ])!;
      expect(second.ops.single.field, 'b');
      expect(second.ops.single.base, [first.hlc]);
      expect(second.parents, [first.id]);
    });

    test('several changes to one record count in order', () {
      final store = memory();
      store.commit('Many', [
        set('1', {'a': 1}),
        del('1'),
        set('1', {'a': 2}),
        set('2', {'a': 1}),
        del('2'),
      ]);
      expect(dump(store), {
        'task/1': {'a': 2},
        'task/2': 'deleted {"a":1}',
      });
    });

    test('a record without fields can be created', () {
      final store = memory();
      expect(store.commit('Add', [set('1', {})]), isNotNull);
      expect(store.all('task').single.fields, isEmpty);
    });

    test('deleted records leave all but stay readable', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      expect(store.commit('Delete', [del('1')]), isNotNull);
      expect(store.all('task'), isEmpty);
      expect(store.get('task', '1')!.deleted, isTrue);
      expect(store.get('task', '1')!.fields, {'a': 1});
      expect(store.commit('Delete', [del('1')]), isNull);
    });

    test('setting a deleted record brings it back', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      store.commit('Delete', [del('1')]);
      expect(
        store.commit('Again', [
          set('1', {'a': 1}),
        ]),
        isNotNull,
      );
      expect(store.all('task').single.fields, {'a': 1});
    });

    test('refuses bad names and values without writing', () {
      final store = memory();
      for (final bad in [
        set('', {'a': 1}),
        set('1', {'': 1}),
        set('1', {'_deleted': true}),
        set('1', {'a': double.nan}),
        set('1', {'a': DateTime(2026)}),
        const Change.set('', '1', {'a': 1}),
        del('\ud800'),
      ]) {
        expect(
          () => store.commit('Bad', [
            set('9', {'a': 1}),
            bad,
          ]),
          throwsArgumentError,
        );
      }
      expect(store.history(), isEmpty);
      expect(store.get('task', '9'), isNull);
    });

    test('refuses to write what other devices would refuse', () {
      final store = memory('a');
      final limit = DateTime.utc(10000).millisecondsSinceEpoch - 1;
      store.applyRemote([
        Commit.create(
          parents: const [],
          device: 'b',
          hlc: Hlc(limit, Hlc.maxCounter, 'b'),
          message: 'Forged',
          ops: [const Op(type: 'task', id: '1', field: 'a', value: 1)],
        ),
      ]);
      final before = dump(store);
      expect(
        () => store.commit('Edit', [
          set('1', {'a': 2}),
        ]),
        throwsFormatException,
      );
      expect(dump(store), before);
      expect(store.history(), hasLength(1));
      store.rebuild();
      expect(dump(store), before);
    });

    test('later edits to the given or returned values do not leak in', () {
      final store = memory();
      final tags = ['a'];
      store.commit('Add', [
        set('1', {'tags': tags}),
      ]);
      tags.add('b');
      (store.get('task', '1')!.fields['tags']! as List).add('c');
      expect(store.get('task', '1')!.fields, {
        'tags': ['a'],
      });
    });

    test('text of any kind comes back unchanged', () {
      final store = memory();
      const text = 'é "q" \u0000 \u{1F600} \n日本';
      store.commit(text, [
        set(text, {text: text}),
      ]);
      expect(store.get('task', text)!.fields, {text: text});
      expect(store.history(type: 'task', id: text).single.message, text);
    });
  });

  group('disk', () {
    test('everything is there after reopening', () {
      final path = tempPath();
      var store = Store.open(path, clock: clock);
      final device = store.device;
      final last = store.commit('Add', [
        set('1', {'a': 1}),
      ])!;
      store.setDeviceValue('pin', 'x');
      final before = dump(store);
      store.close();

      clock.advance(const Duration(days: -3));
      store = Store.open(path, clock: clock);
      addTearDown(store.close);
      expect(dump(store), before);
      expect(store.device, device);
      expect(store.deviceValue('pin'), 'x');
      expect(store.history().single.toJson(), last.toJson());
      final next = store.commit('Edit', [
        set('1', {'a': 2}),
      ])!;
      expect(next.hlc.compareTo(last.hlc), greaterThan(0));
      expect(next.parents, [last.id]);
      expect(store.get('task', '1')!.fields, {'a': 2});
    });

    test('uses WAL with full syncing', () {
      final path = tempPath();
      final store = Store.open(path, clock: clock);
      addTearDown(store.close);
      expect(File('$path-wal').existsSync(), isTrue);
      expect(store.synchronous, 2);
    });

    test('two open stores on one file never reuse a clock', () {
      final path = tempPath();
      final a = Store.open(path, clock: clock);
      final b = Store.open(path, clock: clock);
      addTearDown(a.close);
      addTearDown(b.close);
      expect(a.device, b.device);
      final clocks = <Hlc>{};
      for (var i = 0; i < 5; i++) {
        clocks.add(
          a.commit('A', [
            set('1', {'a': i}),
          ])!.hlc,
        );
        clocks.add(
          b.commit('B', [
            set('1', {'a': -i - 1}),
          ])!.hlc,
        );
      }
      expect(clocks, hasLength(10));
      expect(a.get('task', '1')!.fields, {'a': -5});
    });

    test('a failure halfway leaves commits and records unchanged', () async {
      final path = tempPath();
      final store = Store.open(path, clock: clock);
      addTearDown(store.close);
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      final before = dump(store);
      final events = <Set<String>>[];
      store.changes.listen(events.add);
      await pumpEventQueue();

      final remote = memory('b');
      remote.commit('Remote', [
        set('2', {'a': 1}),
      ]);

      // Record writes come last, so the commit itself is already in place
      // when this makes the transaction fail.
      final other = sqlite3.open(path);
      addTearDown(other.close);
      for (final event in ['INSERT', 'UPDATE']) {
        other.execute(
          'CREATE TRIGGER fail_$event BEFORE $event ON records '
          "BEGIN SELECT RAISE(ABORT, 'broken'); END",
        );
      }
      expect(
        () => store.commit('Edit', [
          set('1', {'a': 2}),
        ]),
        throwsA(isA<SqliteException>()),
      );
      expect(
        () => store.applyRemote(remote.history()),
        throwsA(isA<SqliteException>()),
      );
      expect(store.rebuild, throwsA(isA<SqliteException>()));
      // Screens show these errors, so they must not quote what was written.
      expect(
        () => store.commit('Edit', [
          set('1', {'a': 'SECRET'}),
        ]),
        throwsA(
          predicate(
            (e) =>
                '$e'.contains('broken') &&
                !'$e'.contains('SECRET') &&
                !'$e'.contains('INSERT') &&
                !'$e'.contains('parameters'),
          ),
        ),
      );
      await pumpEventQueue();
      expect(events, isEmpty);
      expect(dump(store), before);
      expect(store.history(), hasLength(1));

      other.execute('DROP TRIGGER fail_INSERT');
      other.execute('DROP TRIGGER fail_UPDATE');
      final next = store.commit('Edit', [
        set('1', {'a': 2}),
      ])!;
      expect(next.parents, [store.history().last.id]);
      expect(next.ops.single.base, [store.history().last.hlc]);
      expect(dump(store), {
        'task/1': {'a': 2},
      });
    });

    test('refuses a foreign database whatever its version and journal', () {
      for (final version in [0, 1, 99]) {
        final path = tempPath();
        final db = sqlite3.open(path);
        // Leave the WAL file behind, as a crash of the other app would.
        db.config.setIntConfig(1006, 1); // SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE
        db.execute('PRAGMA journal_mode = WAL');
        db.userVersion = version;
        db.execute('CREATE TABLE notes(x)');
        db.close();
        final files = [File(path), File('$path-wal')];
        final before = [for (final file in files) file.readAsBytesSync()];
        expect(before.last, isNotEmpty);
        expect(
          () => Store.open(path, clock: clock),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              'Not a borrd database',
            ),
          ),
          reason: 'version $version',
        );
        expect([for (final file in files) file.readAsBytesSync()], before);
      }
    });

    // An open file cannot be replaced or deleted on Windows.
    test(
      'lets go of a file it refuses',
      () {
        final path = tempPath();
        final db = sqlite3.open(path);
        db.execute('CREATE TABLE notes(x)');
        db.close();
        expect(() => Store.open(path, clock: clock), throwsFormatException);
        final open = [
          for (final handle in Directory('/proc/self/fd').listSync())
            if (handle is Link || handle is File)
              if (_targetOf(handle.path).startsWith(path)) handle.path,
        ];
        expect(open, isEmpty);
      },
      skip: Directory('/proc/self/fd').existsSync()
          ? false
          : 'Counts open files in /proc',
    );

    test('does not switch a foreign database to WAL', () {
      final path = tempPath();
      final db = sqlite3.open(path);
      db.execute('CREATE TABLE notes(x)');
      db.userVersion = 1;
      db.close();
      final before = File(path).readAsBytesSync();
      expect(() => Store.open(path, clock: clock), throwsFormatException);
      expect(File(path).readAsBytesSync(), before);
    });

    test('merges the WAL file into the database when closed', () {
      final path = tempPath();
      final store = Store.open(path, clock: clock);
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      store.close();
      expect(File('$path-wal').existsSync(), isFalse);
    });

    test('refuses files it does not know and leaves them alone', () {
      final foreign = tempPath();
      final db = sqlite3.open(foreign);
      db.execute('CREATE TABLE notes(x)');
      db.close();
      final newer = tempPath();
      Store.open(newer, clock: clock).close();
      final db2 = sqlite3.open(newer);
      db2.userVersion = 99;
      db2.close();
      final junk = tempPath();
      File(junk).writeAsStringSync('not a database ' * 100);
      for (final path in [foreign, newer]) {
        final bytes = File(path).readAsBytesSync();
        expect(
          () => Store.open(path, clock: clock),
          throwsFormatException,
          reason: path,
        );
        expect(File(path).readAsBytesSync(), bytes);
      }
      expect(
        () => Store.open(junk, clock: clock),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('device values', () {
    test('can be set, replaced and removed, and stay out of commits', () {
      final store = memory('a');
      expect(store.device, 'a');
      expect(store.deviceValue('pin'), isNull);
      store.setDeviceValue('pin', '1');
      store.setDeviceValue('pin', '2');
      expect(store.deviceValue('pin'), '2');
      store.setDeviceValue('pin', null);
      expect(store.deviceValue('pin'), isNull);
      expect(store.history(), isEmpty);
    });

    test('cannot replace the device id', () {
      final store = memory('a');
      expect(
        () => store.setDeviceValue(Store.deviceIdKey, 'b'),
        throwsArgumentError,
      );
      expect(store.deviceValue(Store.deviceIdKey), 'a');
    });

    test('each new database gets its own id', () {
      expect(memory().device, isNot(memory().device));
    });
  });

  group('changes', () {
    test('names the changed types once, after the write is visible', () async {
      final store = memory('a');
      final seen = <(String, int)>[];
      store.changes.listen((types) {
        seen.add((
          (types.toList()..sort()).join(' '),
          store.all('task').length,
        ));
      });
      store.commit('Add', [
        set('1', {'a': 1}),
        const Change.set('habit', '1', {'a': 1}),
      ]);
      await pumpEventQueue();
      expect(seen, [('habit task', 1)]);

      store.commit('Same', [
        set('1', {'a': 1}),
      ]);
      store.applyRemote(store.history());
      await pumpEventQueue();
      expect(seen, hasLength(1));

      final other = memory('b');
      other.commit('Add', [
        set('2', {'a': 1}),
      ]);
      store.applyRemote(other.history());
      await pumpEventQueue();
      expect(seen.last, ('task', 2));
    });

    test('stay quiet for a commit without operations', () async {
      final store = memory('a');
      final seen = <Set<String>>[];
      store.changes.listen(seen.add);
      store.applyRemote([
        Commit.create(
          parents: const [],
          device: 'b',
          hlc: Hlc(1, 0, 'b'),
          message: 'Empty',
          ops: const [],
        ),
      ]);
      await pumpEventQueue();
      expect(store.history(), hasLength(1));
      expect(seen, isEmpty);
    });

    test('a listener may write', () async {
      final store = memory('a');
      store.changes.listen((types) {
        if (types.contains('task')) {
          store.commit('Log', [
            const Change.set('log', '1', {'a': 1}),
          ]);
        }
      });
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      await pumpEventQueue();
      expect(store.all('log'), hasLength(1));
    });
  });

  group('history', () {
    test('is newest first and can be paged and filtered', () {
      final store = memory('a');
      for (var i = 0; i < 5; i++) {
        store.commit('$i', [
          set('${i % 2}', {'a': i, 'b': i}),
        ]);
      }
      store.commit('habit', [
        const Change.set('habit', '0', {'a': 1}),
      ]);
      List<String> messages(List<Commit> commits) => [
        for (final commit in commits) commit.message,
      ];
      expect(messages(store.history()), ['habit', '4', '3', '2', '1', '0']);
      expect(messages(store.history(limit: 2, offset: 1)), ['4', '3']);
      expect(messages(store.history(type: 'task', limit: 2)), ['4', '3']);
      expect(messages(store.history(type: 'task', id: '0')), ['4', '2', '0']);
      expect(messages(store.history(id: '0')), ['habit', '4', '2', '0']);
    });

    test('commitsSince gives the unknown commits, oldest first', () {
      final store = memory('a');
      final ids = [
        for (var i = 0; i < 4; i++)
          store.commit('$i', [
            set('1', {'a': i}),
          ])!.id,
      ];
      expect([for (final c in store.commitsSince({})) c.id], ids);
      expect(
        [
          for (final c in store.commitsSince({ids[1], ids[3], 'x'})) c.id,
        ],
        [ids[0], ids[2]],
      );
    });
  });

  group('restore', () {
    test('brings back a deleted record with a new commit', () {
      final store = memory();
      final add = store.commit('Add', [
        set('1', {'a': 1, 'b': 1}),
      ])!;
      store.commit('Edit', [
        set('1', {'a': 2}),
      ]);
      store.commit('Delete', [del('1')]);
      store.restore(add.id);
      expect(dump(store), {
        'task/1': {'a': 1, 'b': 1},
      });
      expect(store.history(), hasLength(4));
      expect(store.history().first.message, 'Restored: Add');
    });

    test('restores the whole record, not only what the commit wrote', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1, 'b': 1}),
      ]);
      final edit = store.commit('Edit', [
        set('1', {'a': 2}),
      ])!;
      store.commit('Later', [
        set('1', {'a': 3, 'b': 3, 'c': 3}),
        set('2', {'a': 3}),
      ]);
      store.restore(edit.id);
      expect(dump(store), {
        'task/1': {'a': 2, 'b': 1},
        'task/2': {'a': 3},
      });
      store.rebuild();
      expect(store.get('task', '1')!.fields, {'a': 2, 'b': 1});
    });

    test('restoring a delete deletes again', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      final delete = store.commit('Delete', [del('1')])!;
      store.commit('Again', [
        set('1', {'a': 2}),
      ]);
      store.restore(delete.id);
      expect(dump(store), {'task/1': 'deleted {"a":1}'});
    });

    test('writes nothing when all is already so', () {
      final store = memory();
      store.commit('Add', [
        set('1', {'a': 1}),
      ]);
      store.restore(store.history().single.id);
      expect(store.history(), hasLength(1));
    });

    test('ignores what the commit could not know', () {
      final a = memory('a');
      final b = memory('b');
      a.commit('Add', [
        set('1', {'a': 1}),
      ]);
      sync(a, b);
      a.commit('A', [
        set('1', {'b': 'a'}),
      ]);
      clock.advance(const Duration(minutes: 1));
      final edit = b.commit('B', [
        set('1', {'a': 2}),
      ])!;
      sync(a, b);
      a.restore(edit.id);
      expect(a.get('task', '1')!.fields, {'a': 2});
    });

    test('refuses unknown commits and gaps in the history', () {
      final a = memory('a');
      expect(() => a.restore('x'), throwsArgumentError);
      a.commit('Add', [
        set('1', {'a': 1, 'b': 1}),
      ]);
      final edit = a.commit('Edit', [
        set('1', {'a': 2}),
      ])!;
      final b = memory('b');
      b.applyRemote([edit]);
      expect(() => b.restore(edit.id), throwsStateError);
      expect(b.history(), hasLength(1));
      b.applyRemote(a.history());
      b.restore(edit.id);
      expect(b.get('task', '1')!.fields, {'a': 2, 'b': 1});
    });
  });

  group('rebuild', () {
    test('repairs damaged tables and keeps device values', () {
      final path = tempPath();
      final store = Store.open(path, clock: clock);
      addTearDown(store.close);
      store.setDeviceValue('pin', 'x');
      final first = store.commit('Add', [
        set('1', {'a': 1}),
        set('2', {'a': 1}),
      ])!;
      store.commit('Edit', [
        set('1', {'a': 2}),
        del('2'),
      ]);
      final before = dump(store);
      final other = sqlite3.open(path);
      addTearDown(other.close);
      for (final table in [
        'records',
        'versions',
        'replaced',
        'touched',
        'parents',
        'heads',
      ]) {
        other.execute('DELETE FROM $table');
      }
      expect(store.get('task', '1'), isNull);
      store.rebuild();
      expect(dump(store), before);
      expect(store.deviceValue('pin'), 'x');
      expect(store.history(type: 'task', id: '2'), hasLength(2));
      final next = store.commit('Next', [
        set('1', {'a': 3}),
      ])!;
      expect(next.parents, [store.history()[1].id]);
      store.restore(first.id);
      expect(store.get('task', '2')!.deleted, isFalse);
    });

    test('refuses a commit that was damaged on disk', () {
      final path = tempPath();
      final store = Store.open(path, clock: clock);
      addTearDown(store.close);
      store.commit('Add', [
        set('1', {'a': 'good'}),
      ]);
      final before = dump(store);
      final other = sqlite3.open(path);
      addTearDown(other.close);
      other.execute("UPDATE commits SET body = replace(body, 'good', 'evil')");
      expect(store.rebuild, throwsFormatException);
      expect(dump(store), before);
    });
  });

  test('commits can be sent as JSON text', () {
    final a = memory('a');
    a.commit('Add', [
      set('1', {'a': 1.0, 'b': 'é'}),
    ]);
    final wire = jsonEncode([for (final c in a.commitsSince({})) c.toJson()]);
    final b = memory('b');
    b.applyRemote([
      for (final json in jsonDecode(wire) as List) Commit.fromJson(json),
    ]);
    expect(dump(b), dump(a));
  });
}

/// Where a link in /proc leads, or nothing if it is gone already.
String _targetOf(String link) {
  try {
    return Link(link).targetSync();
  } on FileSystemException {
    return '';
  }
}
