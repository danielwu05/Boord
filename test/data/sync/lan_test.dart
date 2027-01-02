import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/data/sync/cloud.dart';
import 'package:borrd/data/sync/lan.dart';
import 'package:borrd/data/sync/vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final home = InternetAddress.loopbackIPv4;
  final time = DateTime(2027, 1, 2, 10);
  late Store a, b;
  late Uint8List key;
  late LanServer server;

  DeviceInfo info(String name) => DeviceInfo(id: name, name: name, at: time);
  LanPlace place() => (address: home, port: server.port);

  setUp(() async {
    a = Store.memory(clock: FakeClock(time), device: 'a');
    b = Store.memory(clock: FakeClock(time), device: 'b');
    key = randomBytes(32);
    server = await LanServer.open(
      key: key,
      store: b,
      me: () => info('b'),
      address: home,
      port: 0,
    );
  });
  tearDown(() async {
    await server.close();
    a.close();
    b.close();
  });

  void write(Store store, int from, int to) {
    for (var i = from; i < to; i++) {
      store.commit('$i', [
        Change.set('note', '$i', {'text': 'text $i'}),
      ]);
    }
  }

  test('two devices exchange only what is missing', () async {
    write(a, 0, 4000);
    write(b, 4000, 4010);
    LanResult? seen;
    server.onSynced = (result, _) => seen = result;
    final first = await askToSync(a, key, place(), info('a'), port: 1234);
    expect((first.received, first.sent, first.device.name), (10, 4000, 'b'));
    expect(a.commitIds(), b.commitIds());
    for (var i = 0; i < 100 && seen == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect((seen!.device.name, seen!.port, seen!.received), ('a', 1234, 4000));
    write(b, 5000, 5001);
    final second = await askToSync(a, key, place(), info('a'));
    expect((second.received, second.sent), (1, 0));
  });

  test('a device with another key gets nothing', () async {
    write(b, 0, 5);
    await expectLater(
      askToSync(a, randomBytes(32), place(), info('a')),
      throwsA(isA<SyncException>()),
    );
    expect(a.commitCount, 0);
    // The server still answers others.
    expect((await askToSync(a, key, place(), info('a'))).received, 5);
  });

  test('noise does not disturb the server', () async {
    for (final noise in [
      <int>[],
      List.filled(500, 7),
      [...'borrd1'.codeUnits, 0, ...List.filled(32, 1), 255, 255, 255, 255, 0],
      [...'borrd1'.codeUnits, 9, ...List.filled(40, 1)],
    ]) {
      final socket = await Socket.connect(home, server.port);
      socket.add(noise);
      await socket.flush();
      socket.destroy();
    }
    expect((await askToSync(a, key, place(), info('a'))).received, 0);
  });

  test('a code pairs one device, once', () async {
    final code = newPairCode();
    expect(code, matches(r'^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$'));
    final right = (await pairKey(code))!;
    expect(await pairKey(code.toLowerCase().replaceAll('-', ' ')), right);
    expect(await pairKey('ABCD'), isNull);

    DeviceInfo? paired;
    server.offer(right, {'secret': 1}, (device) => paired = device);
    final wrong = (await pairKey(newPairCode()))!;
    await expectLater(
      askToPair(wrong, place(), info('a')),
      throwsA(isA<SyncException>()),
    );
    final (setUp, from, _) = await askToPair(right, place(), info('a'));
    expect((setUp['secret'], from.name), (1, 'b'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(paired!.name, 'a');
    await expectLater(
      askToPair(right, place(), info('a')),
      throwsA(isA<SyncException>()),
    );
  });

  test('guessing a code ends the offer', () async {
    final right = randomBytes(32);
    server.offer(right, {}, (_) {});
    for (var i = 0; i < 5; i++) {
      await expectLater(
        askToPair(randomBytes(32), place(), info('a')),
        throwsA(isA<SyncException>()),
      );
    }
    await expectLater(
      askToPair(right, place(), info('a')),
      throwsA(isA<SyncException>()),
    );
  });

  test('only a device with the key is found', () async {
    Future<List<LanPlace>> find(List<int> key) => findOnLan(
      key,
      to: home,
      port: server.finderPort!,
      wait: const Duration(milliseconds: 300),
    );
    expect((await find(key)).single.port, server.port);
    expect(await find(randomBytes(32)), isEmpty);
  });
}
