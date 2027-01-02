import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/data/sync/cloud.dart';
import 'package:borrd/data/sync/lan.dart';
import 'package:borrd/data/sync/vault.dart';
import 'package:borrd/data/sync/webdav.dart';
import 'package:borrd/features/sync/sync_state.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../data/sync/dav_server.dart';

/// The local network of a test, on this computer alone.
class _Lan extends Lan {
  _Lan(this.ports);

  final Set<int> ports;

  @override
  Future<LanServer> open({
    required Uint8List key,
    required Store store,
    required DeviceInfo Function() me,
  }) async {
    final server = await LanServer.open(
      key: key,
      store: store,
      me: me,
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    ports.add(server.port);
    return server;
  }

  @override
  Future<List<LanPlace>> find(List<int> key, {int? exceptPort}) async => [
    for (final port in ports)
      if (port != exceptPort)
        ...await findOnLan(
          key,
          to: InternetAddress.loopbackIPv4,
          port: port,
          // Enough for a busy computer; the app itself waits longer.
          wait: const Duration(milliseconds: 500),
        ),
  ];
}

class _Device {
  _Device(String id, Set<int> ports) {
    store = Store.memory(clock: clock, device: id);
    app = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        secureStoreProvider.overrideWithValue(secrets),
        lanProvider.overrideWithValue(_Lan(ports)),
      ],
    );
    addTearDown(() {
      app.dispose();
      store.close();
    });
  }

  final clock = FakeClock(DateTime(2027, 1, 2, 10));
  final secrets = FakeSecureStore();
  late final Store store;
  late final ProviderContainer app;

  SyncController get sync => app.read(syncProvider.notifier);
  SyncState get state => app.read(syncProvider);

  void write(String id) => store.commit('w', [
    Change.set('note', id, {'text': id}),
  ]);
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

void main() {
  const passphrase = 'correct horse battery';
  late DavServer server;
  late _Device a, b;

  setUp(() async {
    await (server = DavServer()).start();
    final ports = <int>{};
    a = _Device('aaaaaaaa-1', ports);
    b = _Device('bbbbbbbb-2', ports);
  });
  tearDown(() => server.stop());

  WebDavLogin login([String password = 'pass word']) =>
      WebDavLogin(address: server.address, user: 'mé', password: password);

  test('two devices meet through a server with one passphrase', () async {
    a
      ..sync.setLan(false)
      ..write('1');
    b
      ..sync.setLan(false)
      ..write('2');
    await a.sync.setUp(passphrase, login());
    await _until(() => a.state.lastAt != null);
    await expectLater(
      b.sync.setUp('another passphrase', login()),
      throwsA(isA<SyncException>()),
    );
    expect(b.state.isOn, isFalse);
    await b.sync.setUp(passphrase, login());
    await _until(() => b.state.lastAt != null);
    await a.sync.sync();
    expect(a.store.commitIds(), b.store.commitIds());
    expect(a.state.devices.single.byServer, isTrue);
    expect(a.state.problem, isNull);
    // The key and the password are in the secure store alone.
    expect(a.store.deviceValue('sync'), isNot(contains('pass word')));
    expect(a.secrets.values['sync'], contains('pass word'));
  });

  test('a code is enough to join, and then the network will do', () async {
    a.write('1');
    await a.sync.setUp(passphrase);
    await _until(() => !a.state.isWorking);
    String? joined;
    final offer = await a.sync.offer((name) => joined = name);
    b.sync.rename('Phone');
    await b.sync.join(offer.code.toLowerCase(), '');
    await _until(() => b.store.commitCount == 1);
    expect(joined, 'Phone');
    b.write('2');
    await b.sync.sync();
    await _until(() => a.store.commitCount == 2);
    expect(a.state.devices.single.info.name, 'Phone');
    expect(a.state.devices.single.byLan, isTrue);
  });

  test('a problem is told, and ends by itself', () async {
    a.sync.setLan(false);
    await a.sync.setUp(passphrase, login());
    await _until(() => !a.state.isWorking);
    final last = a.state.lastAt;
    await server.stop();
    a
      ..write('1')
      ..clock.advance(const Duration(hours: 1));
    await a.sync.sync();
    expect(a.state.problem, contains('could not be reached'));
    expect((a.state.waiting, a.state.lastAt), (1, last));
    await (server = DavServer()).start();
    // Another server: everything goes up again.
    await a.sync.setServer(login());
    await _until(() => !a.state.isWorking);
    expect((a.state.problem, a.state.waiting), (null, 0));
    expect(server.files.keys.where((f) => f.contains('/c-')), hasLength(1));
  });

  test('a lost key is told, and stopping starts over', () async {
    a.sync.setLan(false);
    await a.sync.setUp(passphrase);
    await _until(() => !a.state.isWorking);
    a.secrets.values.clear();
    a.app.invalidate(syncProvider);
    expect(a.state.isOn, isTrue);
    await a.sync.sync();
    expect(a.state.problem, contains('lost the key'));
    await a.sync.stop();
    expect((a.state.isOn, a.state.problem), (false, null));
  });

  test('a folder of another set-up is not mixed in', () async {
    a.sync.setLan(false);
    b.sync.setLan(false);
    await a.sync.setUp(passphrase, login());
    await b.sync.setUp('something else entirely');
    await expectLater(b.sync.setServer(login()), throwsA(isA<SyncException>()));
    expect(b.state.serverAddress, isNull);
  });
}
