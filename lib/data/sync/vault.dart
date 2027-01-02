import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';

import '../commit.dart';

/// A sentence that can be shown to the user.
class SyncException implements Exception {
  const SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The key that all devices of one person share, and what is needed to make it
/// again from the passphrase.
///
/// Everything that leaves the device is encrypted with it: with
/// XChaCha20-Poly1305 and a random nonce for each message. Argon2id makes the
/// key from the passphrase, so that guessing is slow.
class Vault {
  const Vault({required this.id, required this.salt, required this.key});

  /// Random. Tells two set-ups apart, also with the same passphrase.
  final String id;
  final Uint8List salt;
  final Uint8List key;

  static const shortestPassphrase = 10;
  static const _format = 1;
  static const _checkName = 'vault';

  // The second of the settings that RFC 9106 recommends, for less memory.
  static const _memory = 64 * 1024, _rounds = 3, _lanes = 4;

  static Future<Vault> create(String passphrase) async {
    final salt = randomBytes(16);
    return Vault(
      id: _hex(randomBytes(16)),
      salt: salt,
      key: await compute(_derive, (passphrase, salt)),
    );
  }

  /// What the folder on the server says about the key. It holds nothing secret.
  Future<Uint8List> describe() async => utf8.encode(
    jsonEncode({
      'borrd sync': _format,
      'id': id,
      'salt': base64Encode(salt),
      'check': base64Encode(await seal(_checkName, const [])),
    }),
  );

  /// The vault's id in [description].
  static String idIn(List<int> description) => _read(description).$1;

  /// Throws a [SyncException] when the passphrase is wrong.
  static Future<Vault> open(List<int> description, String passphrase) async {
    final (id, salt, check) = _read(description);
    final vault = Vault(
      id: id,
      salt: salt,
      key: await compute(_derive, (passphrase, salt)),
    );
    if (await vault.unseal(_checkName, check) == null) {
      throw const SyncException('That is not the right passphrase.');
    }
    return vault;
  }

  static (String, Uint8List, Uint8List) _read(List<int> description) {
    try {
      final json = jsonDecode(utf8.decode(description)) as Map;
      if (json['borrd sync'] case final int format when format > _format) {
        throw const SyncException(
          'A newer version of borrd made this. Update borrd on this device.',
        );
      }
      final id = json['id'] as String;
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
        throw const FormatException();
      }
      return (
        id,
        base64Decode(json['salt'] as String),
        base64Decode(json['check'] as String),
      );
    } on SyncException {
      rethrow;
    } catch (_) {
      throw const SyncException(
        'The borrd folder on the server is damaged: vault.json cannot be read.',
      );
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'salt': base64Encode(salt),
    'key': base64Encode(key),
  };

  /// Throws when [json] is not from [toJson].
  factory Vault.fromJson(Map<Object?, Object?> json) => Vault(
    id: json['id']! as String,
    salt: base64Decode(json['salt']! as String),
    key: base64Decode(json['key']! as String),
  );

  /// Encrypts [bytes]. They only open again under the same [name], so a server
  /// cannot pass one file off as another.
  Future<Uint8List> seal(String name, List<int> bytes) =>
      sealWith(key, '$id $name', bytes);

  /// Null when they are damaged, or not for this vault and [name].
  Future<Uint8List?> unseal(String name, List<int> bytes) =>
      unsealWith(key, '$id $name', bytes);

  Future<Uint8List> sealCommits(String name, List<Commit> commits) =>
      compute(_sealCommits, (this, name, commits));

  /// Null when they are damaged or not for this vault and [name].
  Future<List<Commit>?> unsealCommits(String name, Uint8List bytes) =>
      compute(_unsealCommits, (this, name, bytes));
}

Future<Uint8List> _sealCommits((Vault, String, List<Commit>) work) =>
    work.$1.seal(work.$2, packCommits(work.$3));

Future<List<Commit>?> _unsealCommits((Vault, String, Uint8List) work) async {
  final bytes = await work.$1.unseal(work.$2, work.$3);
  return bytes == null ? null : unpackCommits(bytes);
}

Uint8List packCommits(List<Commit> commits) => Uint8List.fromList(
  GZipCodec().encode(
    utf8.encode(jsonEncode([for (final c in commits) c.toJson()])),
  ),
);

/// Throws [FormatException] when they are not commits.
List<Commit> unpackCommits(List<int> bytes) {
  final json = jsonDecode(utf8.decode(GZipCodec().decode(bytes)));
  if (json is! List) throw const FormatException('Not commits');
  return [for (final commit in json) Commit.fromJson(commit)..validate()];
}

const _cipher = DartXchacha20.poly1305Aead();

Future<Uint8List> sealWith(List<int> key, String name, List<int> bytes) async {
  final box = await _cipher.encrypt(
    bytes,
    secretKey: SecretKeyData(key),
    nonce: randomBytes(24),
    aad: utf8.encode(name),
  );
  return box.concatenation();
}

Future<Uint8List?> unsealWith(
  List<int> key,
  String name,
  List<int> bytes,
) async {
  if (bytes.length < 24 + 16) return null;
  try {
    return Uint8List.fromList(
      await _cipher.decrypt(
        SecretBox.fromConcatenation(bytes, nonceLength: 24, macLength: 16),
        secretKey: SecretKeyData(key),
        aad: utf8.encode(name),
      ),
    );
  } on SecretBoxAuthenticationError {
    return null;
  }
}

/// Makes a key for one purpose from another key.
Future<Uint8List> deriveKey(
  List<int> key,
  String purpose, [
  List<int> salt = const [],
]) async => Uint8List.fromList(
  await (await DartHkdf(hmac: DartHmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKeyData(key),
    nonce: salt,
    info: utf8.encode('borrd $purpose'),
  )).extractBytes(),
);

Future<Uint8List> _derive((String, Uint8List) work) =>
    stretch(work.$1, work.$2);

/// A key from something that a person types. Slow on purpose: call it in an
/// isolate.
Future<Uint8List> stretch(String secret, List<int> salt) async {
  final key = await const DartArgon2id(
    parallelism: Vault._lanes,
    memory: Vault._memory,
    iterations: Vault._rounds,
    hashLength: 32,
    // With isolates of its own it shares memory that it frees by hand, and has
    // crashed the whole app by reading it afterwards. This is a little slower.
    maxIsolates: 0,
    blocksPerProcessingChunk: -1,
  ).deriveKey(secretKey: SecretKeyData(utf8.encode(secret)), nonce: salt);
  return Uint8List.fromList(await key.extractBytes());
}

final _random = Random.secure();

Uint8List randomBytes(int length) =>
    Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
