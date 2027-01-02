import 'dart:typed_data';

import 'package:borrd/data/sync/vault.dart';
import 'package:borrd/data/sync/webdav.dart';
import 'package:borrd/platform/web.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dav_server.dart';

void main() {
  late DavServer server;

  setUp(() async => await (server = DavServer()).start());
  tearDown(() => server.stop());

  WebDavFolder folder({String? address, String password = 'pass word'}) =>
      WebDavFolder(
        const HttpWeb(),
        WebDavLogin(
          address: address ?? server.address,
          user: 'mé',
          password: password,
        ),
      );

  test('makes its folder, and keeps files in it', () async {
    final dav = folder();
    expect(await dav.list(), isEmpty);
    final bytes = Uint8List.fromList([1, 2, 255]);
    expect(await dav.write('a b.borrd', bytes, onlyNew: true), isTrue);
    expect(await dav.write('a b.borrd', bytes, onlyNew: true), isFalse);
    expect(server.files.keys, ['/dav/me/borrd/a b.borrd']);
    expect(await dav.list(), {'a b.borrd'});
    expect(await dav.read('a b.borrd'), bytes);
    expect(await dav.read('other'), isNull);
    await dav.delete('a b.borrd');
    await dav.delete('a b.borrd');
    expect(await dav.list(), isEmpty);
  });

  test('says what is wrong', () async {
    Future<void> fails(WebDavFolder dav, String text) => expectLater(
      dav.list(),
      throwsA(
        isA<SyncException>().having((e) => e.message, 'text', contains(text)),
      ),
    );
    await fails(folder(password: 'x'), 'user name and password');
    await fails(
      folder(address: '${server.address}/not/there'),
      'no WebDAV folder',
    );
  });

  test('a password is never sent over the internet unprotected', () {
    for (final address in [
      'http://example.com/dav',
      'http://172.32.0.1/dav',
      'ftp://example.com',
      '',
      'https://example.com/?a=b',
    ]) {
      expect(
        () => WebDavFolder.folderAt(address),
        throwsA(isA<SyncException>()),
        reason: address,
      );
    }
    expect(
      '${WebDavFolder.folderAt('example.com/a b/')}',
      'https://example.com/a%20b/borrd/',
    );
    expect(
      '${WebDavFolder.folderAt('http://192.168.1.5:8080/borrd/')}',
      'http://192.168.1.5:8080/borrd/',
    );
  });
}
