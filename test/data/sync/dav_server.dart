import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// As much of a WebDAV server as borrd uses.
class DavServer {
  final files = <String, Uint8List>{};
  final folders = <String>{'/dav/me/'};
  late final HttpServer _server;

  String get address => 'http://127.0.0.1:${_server.port}/dav/me';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((r) async {
      final body = BytesBuilder();
      await r.forEach(body.add);
      final answer = BytesBuilder();
      r.response.statusCode = _answer(r, body.takeBytes(), answer);
      r.response.add(answer.takeBytes());
      await r.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);

  int _answer(HttpRequest r, Uint8List body, BytesBuilder answer) {
    final path = Uri.decodeComponent(r.uri.path);
    final login = base64Encode(utf8.encode('mé:pass word'));
    if (r.headers.value('authorization') != 'Basic $login') return 401;
    switch (r.method) {
      case 'PROPFIND':
        if (!folders.contains(path)) return 404;
        final names = [
          path,
          for (final f in files.keys)
            if (f.startsWith(path)) Uri.encodeFull(f),
        ];
        answer.add(
          utf8.encode(
            '<?xml version="1.0"?><D:multistatus xmlns:D="DAV:">'
            '${[for (final n in names) '<D:response><D:href>$n</D:href></D:response>'].join()}'
            '</D:multistatus>',
          ),
        );
        return 207;
      case 'MKCOL':
        if (!folders.contains('${File(path).parent.path}/')) return 409;
        return folders.add(path) ? 201 : 405;
      case 'PUT':
        if (r.headers.value('if-none-match') == '*' &&
            files.containsKey(path)) {
          return 412;
        }
        files[path] = body;
        return 201;
      case 'GET':
        if (files[path] case final bytes?) {
          answer.add(bytes);
          return 200;
        }
        return 404;
      case 'DELETE':
        return files.remove(path) == null ? 404 : 204;
    }
    return 501;
  }
}
