import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/backup.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/core/hlc.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import 'store_helpers.dart';

void main() {
  late FakeClock clock;

  Store open([String? device]) {
    final store = Store.memory(clock: clock, device: device);
    addTearDown(store.close);
    return store;
  }

  void write(Store store, String message, List<Change> changes) {
    clock.advance(const Duration(minutes: 1));
    store.commit(message, changes);
  }

  /// Everything restore could change, history included.
  String state(Store store) => jsonEncode([
    dump(store),
    [for (final commit in store.history(limit: -1)) commit.toJson()],
  ]);

  const awkward =
      'a\r\nb\n\nsha256 0\n"q" \\ \u2028 \u0000 \ud800 😀 é e\u0301';

  Store filled([String device = 'laptop']) {
    final store = open(device);
    write(store, 'Added', [
      set('1', {'title': 'Read', 'minutes': 15, 'part': 1.0, 'due': null}),
      const Change.set('diary', 'diary:2026-12-26', {'text': awkward}),
    ]);
    write(store, 'Changed', [
      set('1', {'title': 'Read twice'}),
    ]);
    write(store, 'Deleted', [del('1')]);
    write(store, 'Another', [
      set('2', {'title': 'Write'}),
    ]);
    return store;
  }

  /// [bytes] with other content and a checksum that fits it.
  Uint8List resealed(Uint8List bytes, String Function(String) change) {
    final text = utf8.decode(bytes);
    final content = change(text.substring(0, text.lastIndexOf('sha256 ')));
    return utf8.encode(
      '${content}sha256 ${sha256.convert(utf8.encode(content))}\n',
    );
  }

  setUp(() => clock = FakeClock(DateTime.utc(2026, 12, 26, 12)));

  Future<void> expectRefused(Uint8List bytes, BackupProblem problem) async {
    final store = open('other');
    write(store, 'Mine', [
      set('9', {'title': 'Mine'}),
    ]);
    final before = state(store);
    final result = await restoreBackup(store, bytes);
    expect(result.problem, problem);
    expect(result.message, contains('Nothing was changed'));
    expect(state(store), before);
  }

  test('a round trip gives equal records and history', () async {
    final from = filled();
    final bytes = await exportBackup(from);
    final to = open('phone');
    final result = await restoreBackup(to, bytes);
    expect(result.ok, isTrue);
    expect(result.message, isEmpty);
    expect((result.added, result.known), (4, 0));
    expect(state(to), state(from));
    expect(to.get('diary', 'diary:2026-12-26')!.fields['text'], awkward);
    expect(await exportBackup(to), bytes);
  });

  // NEVER regenerate or edit test/data/backups/format_1.*. They were made by
  // the first version that could write backups (c85d670), and stand for the
  // files that people have. If this fails, borrd can no longer read those: fix
  // the code. A new format gets files of its own beside these.
  test('a backup from the first version still restores', () async {
    const path = 'test/data/backups/format_1';
    final bytes = File('$path.borrd').readAsBytesSync();
    final expected = jsonDecode(File('$path.json').readAsStringSync()) as Map;
    final store = open('new');
    final result = await restoreBackup(store, bytes);
    expect((result.problem, result.added, result.known), (null, 13, 0));
    expect(jsonDecode(jsonEncode(dump(store))), expected['records']);
    expect([
      for (final conflict in store.conflicts())
        {
          'type': conflict.type,
          'id': conflict.id,
          'field': conflict.field,
          'versions': [
            for (final version in conflict.versions)
              {'value': version.value, 'hlc': version.hlc.toString()},
          ],
        },
    ], expected['conflicts']);
    expect(
      jsonDecode(
        jsonEncode([for (final c in store.history(limit: -1)) c.toJson()]),
      ),
      expected['history'],
    );
  });

  test('an empty store round trips', () async {
    final to = open();
    final result = await restoreBackup(to, await exportBackup(open()));
    expect((result.ok, result.added, result.known), (true, 0, 0));
    expect(to.history(), isEmpty);
  });

  test('device values stay out of the file, and out of the way', () async {
    final from = filled()..setDeviceValue('app_lock', 'the-secret-hash');
    final bytes = await exportBackup(from);
    expect(utf8.decode(bytes), isNot(contains('app_lock')));
    expect(utf8.decode(bytes), isNot(contains('the-secret-hash')));
    final to = open('phone')..setDeviceValue('app_lock', 'own');
    await restoreBackup(to, bytes);
    expect(to.device, 'phone');
    expect(to.deviceValue('app_lock'), 'own');
  });

  test('restoring twice changes nothing the second time', () async {
    final bytes = await exportBackup(filled());
    final to = open('phone');
    await restoreBackup(to, bytes);
    final before = state(to);
    final changes = <Set<String>>[];
    to.changes.listen(changes.add);
    final result = await restoreBackup(to, bytes);
    expect((result.ok, result.added, result.known), (true, 0, 4));
    expect(state(to), before);
    expect(changes, isEmpty);
  });

  test(
    'an old backup keeps newer local data and adds what is missing',
    () async {
      final store = filled();
      final bytes = await exportBackup(store);
      write(store, 'Newer', [
        set('2', {'title': 'Newer title'}),
        set('3', {'title': 'Only here'}),
        const Change.set('diary', 'diary:2026-12-26', {'text': 'Newer text'}),
      ]);
      final before = state(store);
      expect((await restoreBackup(store, bytes)).added, 0);
      expect(state(store), before);

      final other = open('other');
      write(other, 'Mine', [
        set('7', {'title': 'Mine'}),
      ]);
      expect((await restoreBackup(other, bytes)).added, 4);
      expect(other.get('task', '7')!.fields['title'], 'Mine');
      expect(other.get('task', '2')!.fields['title'], 'Write');
      expect(other.get('task', '1')!.deleted, isTrue);
    },
  );

  test('both texts of a diary day written on two devices are kept', () async {
    final a = open('a'), b = open('b');
    write(a, 'A', [
      const Change.set('diary', 'd', {'text': 'from a'}),
    ]);
    write(b, 'B', [
      const Change.set('diary', 'd', {'text': 'from b'}),
    ]);
    await restoreBackup(b, await exportBackup(a));
    expect(b.conflicts().single.versions.map((v) => v.value), [
      'from b',
      'from a',
    ]);
    final c = open('c');
    await restoreBackup(c, await exportBackup(b));
    expect(dump(c), dump(b));
  });

  test('a file cut at any place is refused', () async {
    final store = open('laptop');
    write(store, 'One', [
      set('1', {'title': 'Read'}),
    ]);
    final bytes = await exportBackup(store);
    final to = open('phone');
    for (var length = 0; length < bytes.length; length++) {
      final result = await restoreBackup(to, bytes.sublist(0, length));
      expect(result.problem, BackupProblem.cutShort, reason: '$length bytes');
    }
    expect(to.history(), isEmpty);
  });

  test('a file with any byte changed is refused', () async {
    final store = open('laptop');
    write(store, 'One', [
      set('1', {'title': 'Read'}),
    ]);
    final bytes = await exportBackup(store);
    final to = open('phone');
    for (var at = 0; at < bytes.length; at++) {
      final edited = Uint8List.fromList(bytes)..[at] ^= 1;
      final result = await restoreBackup(to, edited);
      expect(result.ok, isFalse, reason: 'byte $at');
    }
    expect(to.history(), isEmpty);
  });

  test('an edited file is called damaged', () async {
    final bytes = await exportBackup(filled());
    final text = utf8.decode(bytes);
    await expectRefused(
      utf8.encode(text.replaceFirst('Read', 'Read me')),
      BackupProblem.damaged,
    );
    await expectRefused(
      utf8.encode(text.replaceAll('\n', '\r\n')),
      BackupProblem.damaged,
    );
    await expectRefused(utf8.encode('$text\n'), BackupProblem.damaged);
    final lines = text.split('\n')..removeAt(2);
    await expectRefused(utf8.encode(lines.join('\n')), BackupProblem.damaged);
  });

  test('a checksum that was made to fit does not hide a bad commit', () async {
    final bytes = await exportBackup(filled());
    await expectRefused(
      resealed(bytes, (text) => text.replaceFirst('Read', 'Read me')),
      BackupProblem.damaged,
    );
    await expectRefused(
      resealed(bytes, (text) => '$text{"id":1}\n'),
      BackupProblem.damaged,
    );
    await expectRefused(
      resealed(bytes, (text) => '${text}no json\n'),
      BackupProblem.damaged,
    );
  });

  test('a value nested absurdly deep is damage, not a crash', () async {
    for (final depth in [5000, 100000]) {
      final commit = Commit.create(
        parents: const [],
        device: 'x',
        hlc: Hlc(clock.now().millisecondsSinceEpoch, 0, 'x'),
        message: 'Deep',
        ops: [
          const Op(
            type: 'task',
            id: '1',
            field: 'title',
            value: 'HERE',
            base: [],
          ),
        ],
      );
      final line = canonicalJson(commit.toJson())
          .replaceFirst('"HERE"', '${'[' * depth}${']' * depth}');
      final content = 'borrd backup 1\n$line\n';
      await expectRefused(
        utf8.encode(
          '${content}sha256 ${sha256.convert(utf8.encode(content))}\n',
        ),
        BackupProblem.damaged,
      );
    }
  });

  test('a file from a newer version says so', () async {
    final bytes = await exportBackup(filled());
    await expectRefused(
      utf8.encode(
        utf8.decode(bytes).replaceFirst('borrd backup 1', 'borrd backup 2'),
      ),
      BackupProblem.newer,
    );
  });

  test('other files are not borrd backups', () async {
    for (final other in [
      utf8.encode('{"cards": []}'),
      Uint8List.fromList([0x50, 0x4b, 3, 4, ...List.filled(500, 0)]),
      utf8.encode('SQLite format 3'),
    ]) {
      await expectRefused(other, BackupProblem.foreign);
    }
  });

  test('long histories go in steps and report progress', () async {
    final from = open('laptop');
    for (var i = 0; i < 700; i++) {
      from.commit('Task $i', [
        set('${i % 90}', {'title': 'Task $i'}),
      ]);
    }
    final done = <double>[];
    final bytes = await exportBackup(from, onProgress: done.add);
    expect(done, orderedEquals([...done]..sort()));
    expect(done.last, 1);
    expect(done.length, greaterThan(3));
    done.clear();
    final to = open('phone');
    final result = await restoreBackup(to, bytes, onProgress: done.add);
    expect(result.added, 700);
    expect(done, orderedEquals([...done]..sort()));
    expect(done.last, 1);
    expect(done.length, greaterThan(3));
    expect(state(to), state(from));
  });

  test('writes during a backup leave no gap in it', () async {
    final from = open('laptop');
    for (var i = 0; i < 500; i++) {
      from.commit('Task $i', [
        set('$i', {'title': '$i'}),
      ]);
    }
    var extra = 0;
    final bytes = await exportBackup(
      from,
      onProgress: (_) => from.commit('Extra', [
        set('extra', {'n': extra++}),
      ]),
    );
    final to = open('phone');
    final result = await restoreBackup(to, bytes);
    expect(result.known, 0, reason: 'none is in the file twice');
    expect(to.all('task').where((t) => t.id != 'extra'), hasLength(500));
  });

  test(
    'a store that cannot write is reported, and trying again works',
    () async {
      final from = open('laptop');
      for (var i = 0; i < 300; i++) {
        from.commit('Task $i', [
          set('$i', {'title': '$i'}),
        ]);
      }
      final bytes = await exportBackup(from);
      final to = _FullStore(open('phone'), 2);
      final result = await restoreBackup(to, bytes);
      expect(result.problem, BackupProblem.stopped);
      expect(result.added, greaterThan(0));
      expect(result.message, contains('restore the same file again'));
      to.writes = 1000;
      expect((await restoreBackup(to, bytes)).ok, isTrue);
      expect(state(to.store), state(from));
    },
  );

  test('says what stopped a restore, and blames space only for that', () async {
    final from = filled();
    final bytes = await exportBackup(from);
    SqliteException sqlite(int code, String message) => SqliteException(
      extendedResultCode: code,
      message: message,
      causingStatement: 'INSERT secret',
      parametersToStatement: ['secret'],
    );
    for (final (error, said, space) in [
      (sqlite(13, 'database or disk is full'), 'no free space', true),
      (sqlite(8, 'readonly database'), 'readonly database', false),
      (StateError('odd'), 'odd', false),
    ]) {
      final to = _FullStore(open(), 0)..error = error;
      final result = await restoreBackup(to, bytes);
      expect(result.problem, BackupProblem.stopped);
      expect(result.cause, same(error));
      expect(result.message, contains(said));
      expect(result.message, contains('Nothing was changed'));
      expect(result.message, isNot(contains('secret')));
      expect(result.message.contains('space'), space);
    }
  });
}

/// Refuses writes after the first [writes].
class _FullStore implements Store {
  _FullStore(this.store, this.writes);

  final Store store;
  int writes;
  Object error = StateError('disk full');

  @override
  void applyRemote(List<Commit> commits) {
    if (writes-- <= 0) throw error;
    store.applyRemote(commits);
  }

  @override
  List<Commit> history({
    int limit = 100,
    int offset = 0,
    String? type,
    String? id,
  }) => store.history(limit: limit, offset: offset, type: type, id: id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
