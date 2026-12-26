import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'store_helpers.dart';

/// Opens each path it is sent, writes to it, and answers with the device id or
/// the error.
void _worker((int, SendPort) start) {
  final (number, results) = start;
  final paths = ReceivePort();
  results.send(paths.sendPort);
  paths.listen((path) {
    if (path == null) return paths.close();
    try {
      final store = Store.open(
        path as String,
        clock: FakeClock(DateTime.utc(2026)),
      );
      store.commit('Add', [
        set('$number', {'a': 1}),
      ]);
      final device = store.device;
      store.close();
      results.send('device $device');
    } catch (e) {
      results.send('$e');
    }
  });
}

void main() {
  // Set TMPDIR to run this on another disk; /tmp is often kept in memory.
  test('instances that create the same database at once all succeed', () async {
    const workers = 4;
    const rounds = 20;
    final dir = Directory.systemTemp.createTempSync('borrd_open');
    addTearDown(() => dir.deleteSync(recursive: true));
    final port = ReceivePort();
    final results = StreamIterator<Object?>(port);
    final sends = <SendPort>[];
    for (var i = 0; i < workers; i++) {
      await Isolate.spawn(_worker, (i, port.sendPort));
      await results.moveNext();
      sends.add(results.current! as SendPort);
    }
    final failures = <Object?>[];
    for (var round = 0; round < rounds; round++) {
      final path = '${dir.path}/$round.db';
      for (final send in sends) {
        send.send(path);
      }
      final devices = <Object?>{};
      for (var i = 0; i < workers; i++) {
        await results.moveNext();
        final result = results.current! as String;
        final into = result.startsWith('device ') ? devices.add : failures.add;
        into(result);
      }
      if (failures.isNotEmpty) continue;
      expect(devices, hasLength(1));
      final store = Store.open(path, clock: FakeClock(DateTime.utc(2026)));
      expect(store.all('task'), hasLength(workers));
      store.close();
    }
    for (final send in sends) {
      send.send(null);
    }
    port.close();
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
