import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How the app reaches the internet. It does so only for what the user set up,
/// and to look for updates.
final webProvider = Provider<Web>((ref) => const HttpWeb());

class WebAnswer {
  const WebAnswer(this.status, this.bytes, [this.headers = const {}]);

  final int status;
  final Uint8List bytes;

  /// With names in lower case.
  final Map<String, String> headers;

  bool get isOk => status >= 200 && status < 300;
}

class WebException implements Exception {
  const WebException(this.message, {this.isOffline = false});

  /// A sentence that can be shown to the user.
  final String message;

  /// Whether the server could not be reached at all.
  final bool isOffline;

  @override
  String toString() => message;
}

abstract class Web {
  /// Sends a request and gives the answer, whatever its status. Throws a
  /// [WebException] when there is none, or one of more than [most] bytes.
  Future<WebAnswer> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    int most = 32 << 20,
    Duration timeout = const Duration(seconds: 30),
  });

  /// Saves what is at [url] as [file], and tells [onBytes] how much there is so
  /// far. That ends the download by giving false. Throws a [WebException].
  Future<void> download(
    Uri url,
    File file, {
    required int most,
    required bool Function(int bytes) onBytes,
  });
}

class HttpWeb implements Web {
  const HttpWeb();

  @override
  Future<WebAnswer> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    int most = 32 << 20,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    return _with((client) async {
      final request = await client.openUrl(method, url);
      // A redirect to another server must not get the password.
      if (headers.keys.any((name) => name.toLowerCase() == 'authorization')) {
        request.followRedirects = false;
      }
      headers.forEach(request.headers.set);
      if (body != null) {
        request
          ..contentLength = body.length
          ..add(body);
      }
      final answer = await request.close().timeout(timeout);
      final bytes = BytesBuilder(copy: false);
      await for (final part in answer.timeout(timeout)) {
        bytes.add(part);
        if (bytes.length > most) throw _tooBig;
      }
      final found = <String, String>{};
      answer.headers.forEach(
        (name, values) => found[name.toLowerCase()] = values.join(', '),
      );
      return WebAnswer(answer.statusCode, bytes.takeBytes(), found);
    });
  }

  static const _tooBig = WebException('The file there is too big.');

  @override
  Future<void> download(
    Uri url,
    File file, {
    required int most,
    required bool Function(int bytes) onBytes,
  }) => _with((client) async {
    const timeout = Duration(seconds: 30);
    final request = await client.getUrl(url);
    final answer = await request.close().timeout(timeout);
    if (answer.statusCode != 200) {
      throw WebException(
        'The server answered with an error (${answer.statusCode}).',
      );
    }
    var size = 0;
    final out = file.openWrite();
    try {
      await out.addStream(
        answer.timeout(timeout).map((part) {
          size += part.length;
          if (size > most) throw _tooBig;
          if (!onBytes(size)) throw const WebException('Stopped.');
          return part;
        }),
      );
    } finally {
      await out.close();
    }
  });

  /// Turns what goes wrong in [work] into a [WebException].
  static Future<T> _with<T>(Future<T> Function(HttpClient client) work) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'borrd';
    try {
      return await work(client);
    } on WebException {
      rethrow;
    } on FileSystemException {
      throw const WebException(
        'The file could not be saved. Is there room on this device?',
      );
    } on HandshakeException {
      throw const WebException(
        'The connection is not safe, so nothing was sent.',
      );
    } on TimeoutException {
      throw const WebException(
        'The server took too long to answer.',
        isOffline: true,
      );
    } on IOException {
      throw const WebException(
        'The server could not be reached. Are you online?',
        isOffline: true,
      );
    } on ArgumentError {
      throw const WebException('This is not a web address.');
    } finally {
      client.close(force: true);
    }
  }
}

/// Answers with [onSend] in tests, and is offline without it.
class FakeWeb implements Web {
  FakeWeb([this.onSend]);

  FutureOr<WebAnswer> Function(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  )?
  onSend;

  /// What was asked for, such as `GET https://…`.
  final asked = <String>[];

  @override
  Future<WebAnswer> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    int most = 32 << 20,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    asked.add('$method $url');
    final answer = onSend;
    if (answer == null) {
      throw const WebException('You are offline.', isOffline: true);
    }
    return answer(method, url, headers, body);
  }

  @override
  Future<void> download(
    Uri url,
    File file, {
    required int most,
    required bool Function(int bytes) onBytes,
  }) async {
    final answer = await send('GET', url);
    if (!answer.isOk) throw WebException('Error ${answer.status}.');
    if (!onBytes(answer.bytes.length)) throw const WebException('Stopped.');
    file.writeAsBytesSync(answer.bytes);
  }
}
