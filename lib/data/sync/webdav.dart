import 'dart:convert';
import 'dart:typed_data';

import '../../platform/web.dart';
import 'cloud.dart';
import 'vault.dart';

/// Where a WebDAV server is and how to sign in.
class WebDavLogin {
  const WebDavLogin({
    required this.address,
    required this.user,
    required this.password,
  });

  final String address, user, password;

  Map<String, Object?> toJson() => {
    'address': address,
    'user': user,
    'password': password,
  };

  /// Throws when [json] is not from [toJson].
  factory WebDavLogin.fromJson(Map<Object?, Object?> json) => WebDavLogin(
    address: json['address']! as String,
    user: json['user']! as String,
    password: json['password']! as String,
  );
}

/// The folder `borrd` at a WebDAV address, such as one of Nextcloud.
class WebDavFolder implements SyncFolder {
  /// Throws a [SyncException] when the address cannot be used.
  WebDavFolder(this._web, WebDavLogin login)
    : _base = folderAt(login.address),
      _headers = {
        'authorization':
            'Basic '
            '${base64Encode(utf8.encode('${login.user}:${login.password}'))}',
      };

  final Web _web;
  final Uri _base;
  final Map<String, String> _headers;

  static Uri folderAt(String address) {
    var text = address.trim();
    if (!text.contains('://')) text = 'https://$text';
    final url = Uri.tryParse(text);
    if (url == null ||
        url.host.isEmpty ||
        (url.scheme != 'https' && url.scheme != 'http') ||
        url.hasQuery ||
        url.hasFragment) {
      throw const SyncException('This is not the address of a WebDAV folder.');
    }
    // The password goes with every request.
    if (url.scheme == 'http' && !_isNear(url.host)) {
      throw const SyncException(
        'The address has to start with https, so that your password is safe on '
        'the way. Only servers in your own network may use http.',
      );
    }
    final parts = [...url.pathSegments.where((p) => p.isNotEmpty)];
    if (parts.lastOrNull != 'borrd') parts.add('borrd');
    return Uri(
      scheme: url.scheme,
      host: url.host,
      port: url.hasPort ? url.port : null,
      pathSegments: [...parts, ''],
    );
  }

  static bool _isNear(String host) {
    if (host == 'localhost' || host == '::1' || host.endsWith('.local')) {
      return true;
    }
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.contains(null)) return false;
    final [a!, b!, _, _] = parts;
    return a == 10 ||
        a == 127 ||
        a == 192 && b == 168 ||
        a == 172 && b >= 16 && b < 32;
  }

  Future<WebAnswer> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    Set<int> also = const {},
  }) async {
    final answer = await _web.send(
      method,
      url,
      headers: {..._headers, ...headers},
      body: body,
      most: 128 << 20,
      timeout: const Duration(minutes: 2),
    );
    if (answer.isOk || also.contains(answer.status)) return answer;
    throw SyncException(switch (answer.status) {
      401 || 403 =>
        'The server did not accept the user name and password. Many servers '
            'need an app password, made in their security settings.',
      404 || 409 => 'There is no WebDAV folder at this address.',
      405 || 501 => 'The server at this address does not do WebDAV.',
      >= 300 && < 400 => 'The server says that the folder has another address.',
      507 || 413 => 'There is no room left on the server.',
      423 => 'The server has locked the folder. borrd tries again later.',
      >= 500 => 'The server has a problem. borrd tries again later.',
      final status => 'The server refused, with the code $status.',
    });
  }

  @override
  Future<Set<String>> list() async {
    Future<WebAnswer> ask() => _send(
      'PROPFIND',
      _base,
      headers: const {
        'depth': '1',
        'content-type': 'application/xml; charset=utf-8',
      },
      body: utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop>'
        '</d:propfind>',
      ),
      also: const {404},
    );
    var answer = await ask();
    if (answer.status == 404) {
      await _send('MKCOL', _base, also: const {405});
      answer = await ask();
    }
    if (answer.status != 207) {
      throw const SyncException(
        'The server at this address does not do WebDAV.',
      );
    }
    final names = <String>{};
    final text = utf8.decode(answer.bytes, allowMalformed: true);
    for (final match in _href.allMatches(text)) {
      final path = match[1]!.trim().replaceAll('&amp;', '&');
      if (path.endsWith('/')) continue;
      try {
        names.add(Uri.decodeComponent(path.split('/').last));
      } on ArgumentError {
        continue; // Not one of ours.
      }
    }
    return names;
  }

  static final _href = RegExp(r'<(?:[\w.-]+:)?href(?:\s[^>]*)?>([^<]*)</');

  Uri _file(String name) => _base.resolve(Uri.encodeComponent(name));

  @override
  Future<Uint8List?> read(String name) async {
    final answer = await _send('GET', _file(name), also: const {404, 410});
    return answer.isOk ? answer.bytes : null;
  }

  @override
  Future<bool> write(
    String name,
    Uint8List bytes, {
    bool onlyNew = false,
  }) async {
    final answer = await _send(
      'PUT',
      _file(name),
      headers: {
        'content-type': 'application/octet-stream',
        if (onlyNew) 'if-none-match': '*',
      },
      body: bytes,
      also: {if (onlyNew) 412},
    );
    return answer.isOk;
  }

  @override
  Future<void> delete(String name) =>
      _send('DELETE', _file(name), also: const {404, 410});
}
