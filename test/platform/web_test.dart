import 'dart:convert';
import 'dart:io';

import 'package:borrd/platform/web.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late Uri url;

  setUp(() async {
    // Tests answer 400 to everything otherwise.
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/a');
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      final answer = request.response;
      switch (request.uri.path) {
        case '/old':
          await answer.redirect(url);
        case '/big':
          answer.add(List.filled(5000, 1));
          await answer.close();
        default:
          answer
            ..statusCode = request.method == 'GET' ? 200 : 201
            ..headers.set('ETag', 'x')
            ..write('${request.method} $body ${request.headers.value('key')}');
          await answer.close();
      }
    });
    addTearDown(() => server.close(force: true));
  });

  const web = HttpWeb();

  test('sends and gets', () async {
    final answer = await web.send(
      'PUT',
      url,
      headers: {'key': 'k'},
      body: utf8.encode('été'),
    );
    expect(answer.status, 201);
    expect(answer.isOk, isTrue);
    expect(answer.headers['etag'], 'x');
    expect(utf8.decode(answer.bytes), 'PUT été k');
  });

  test('follows a redirect, but never with a password', () async {
    final old = url.replace(path: '/old');
    expect((await web.send('GET', old)).status, 200);
    final answer = await web.send('GET', old, headers: {'Authorization': 'x'});
    expect(answer.status, 302);
  });

  test('stops at the limit, and says when nothing answers', () async {
    await expectLater(
      web.send('GET', url.replace(path: '/big'), most: 1000),
      throwsA(isA<WebException>().having((e) => e.isOffline, 'offline', false)),
    );
    await server.close(force: true);
    await expectLater(
      web.send('GET', url),
      throwsA(isA<WebException>().having((e) => e.isOffline, 'offline', true)),
    );
  });

  test('downloads to a file, and stops when told to', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/file');
    final big = url.replace(path: '/big');
    var seen = 0;
    await web.download(
      big,
      file,
      most: 5000,
      onBytes: (bytes) {
        seen = bytes;
        return true;
      },
    );
    expect((seen, file.lengthSync()), (5000, 5000));
    final failed = throwsA(isA<WebException>());
    await expectLater(
      web.download(big, file, most: 4999, onBytes: (_) => true),
      failed,
    );
    await expectLater(
      web.download(big, file, most: 5000, onBytes: (_) => false),
      failed,
    );
  });
}
