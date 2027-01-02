import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/data/sync/cloud.dart';
import 'package:borrd/data/sync/vault.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_folder.dart';

final _time = DateTime(2027, 1, 2, 10);

class _Device {
  _Device(this.letter, this.vault, this.folder) {
    store = Store.memory(
      clock: clock,
      device: '${letter * 8}-0000-4000-8000-000000000000',
    );
    addTearDown(store.close);
  }

  final String letter;
  final Vault vault;
  final FakeFolder folder;
  final clock = FakeClock(_time);
  late final Store store;

  void write(String id, String text) {
    clock.advance(const Duration(seconds: 1));
    store.commit('wrote $id', [
      Change.set('note', id, {'text': text}),
    ]);
  }

  Object? read(String id) => store.get('note', id)?.fields['text'];

  Future<CloudResult> sync() => CloudSync(
    store,
    vault,
    folder,
  ).run(DeviceInfo(id: store.device, name: letter, at: clock.now()));
}

void main() {
  late FakeFolder folder;
  late Vault vault;
  late _Device a, b;

  setUp(() {
    folder = FakeFolder();
    vault = Vault(id: 'v', salt: Uint8List(16), key: randomBytes(32));
    a = _Device('a', vault, folder);
    b = _Device('b', vault, folder);
  });

  test('two devices get what the other wrote', () async {
    a.write('1', 'from a');
    b.write('2', 'from b');
    expect((await a.sync()).sent, 1);
    final second = await b.sync();
    expect((second.received, second.sent), (1, 1));
    expect([for (final d in second.devices) d.name], ['b', 'a']);
    expect((await a.sync()).received, 1);
    expect(a.store.commitIds(), b.store.commitIds());
    expect((a.read('2'), b.read('1')), ('from b', 'from a'));
    // Nothing new is sent or fetched after that.
    final calm = await a.sync();
    expect((calm.received, calm.sent), (0, 0));
  });

  test('the server sees nothing readable', () async {
    a.write('1', 'a very private sentence');
    await a.sync();
    for (final bytes in folder.files.values) {
      expect(String.fromCharCodes(bytes), isNot(contains('private')));
      expect(String.fromCharCodes(bytes), isNot(contains('note')));
    }
  });

  test('a broken connection loses nothing, wherever it breaks', () async {
    for (var i = 0; i < 30; i++) {
      a.write('a$i', '$i');
      await a.sync();
    }
    for (var calls = 0; calls < 40; calls++) {
      a.write('x$calls', '$calls');
      for (final device in [a, b]) {
        folder.left = calls;
        try {
          await device.sync();
        } on SyncException {
          // Tried again below.
        }
      }
    }
    folder.left = null;
    await a.sync();
    await b.sync();
    expect(b.store.commitIds(), a.store.commitIds());
    expect(a.store.commitCount, 70);
  });

  test('many small files become few, for everyone', () async {
    for (var i = 0; i < 200; i++) {
      a.write('a$i', '$i');
      await a.sync();
      if (i % 7 == 0) await b.sync();
    }
    await b.sync();
    expect(folder.files.length, lessThan(30));
    expect(b.store.commitCount, 200);
    final c = _Device('c', vault, folder);
    await c.sync();
    expect(c.store.commitIds(), a.store.commitIds());
  });

  test('files that were lost go up again', () async {
    a.write('1', 'x');
    await a.sync();
    await b.sync();
    folder.files.removeWhere((name, _) => name.startsWith('c-'));
    await b.sync();
    final c = _Device('c', vault, folder);
    await c.sync();
    expect(c.read('1'), 'x');
  });

  test('a damaged file harms nothing, and its content comes back', () async {
    a.write('1', 'x');
    await a.sync();
    final name = folder.files.keys.firstWhere((n) => n.startsWith('c-'));
    final good = folder.files[name]!;
    folder.files[name] = good.sublist(0, good.length - 3);
    final result = await b.sync();
    expect((result.unreadable, result.received), (1, 0));
    folder.files[name] = good;
    expect((await b.sync()).received, 1);
  });

  test('a long history arrives whole', () async {
    a.store.applyRemote(const []);
    for (var i = 0; i < 9000; i++) {
      a.write('${i % 50}', '$i');
    }
    await a.sync();
    expect((await b.sync()).received, 9000);
    expect(b.read('49'), '8999');
  });
}
