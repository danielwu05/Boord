import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

/// What the lock covers.
enum LockScope { app, diary }

/// How long the app may stay in the background before it locks again.
enum RelockDelay {
  none(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const RelockDelay(this.duration);

  final Duration duration;
}

/// What the secure store holds for the app lock: a salted hash of the PIN, the
/// wrong attempts and the lock's settings. Never the PIN itself.
class PinRecord {
  PinRecord({
    required this.salt,
    required this.iterations,
    required this.hash,
    required this.scope,
    required this.relockDelay,
    required this.failures,
    required this.lastFailure,
  });

  /// Throws on anything that is not a complete, sensible record.
  factory PinRecord.parse(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    final pin = PinRecord(
      salt: base64Decode(json['salt']! as String),
      iterations: json['iterations']! as int,
      hash: base64Decode(json['hash']! as String),
      scope: LockScope.values.byName(json['scope']! as String),
      relockDelay: RelockDelay.values.byName(json['relock']! as String),
      failures: json['failures']! as int,
      lastFailure: DateTime.fromMillisecondsSinceEpoch(
        json['lastFailure']! as int,
        isUtc: true,
      ),
    );
    if (pin.salt.length < 16 ||
        pin.hash.length != 32 ||
        pin.iterations < 1 ||
        pin.iterations > 10000000 ||
        pin.failures < 0) {
      throw const FormatException('damaged PIN record');
    }
    return pin;
  }

  final Uint8List salt;
  final int iterations;
  final Uint8List hash;
  final LockScope scope;
  final RelockDelay relockDelay;

  /// Wrong PINs in a row.
  final int failures;
  final DateTime lastFailure;

  PinRecord withAttempt(int failures, DateTime at) =>
      _copy(failures: failures, lastFailure: at);

  PinRecord withSettings(LockScope scope, RelockDelay relockDelay) =>
      _copy(scope: scope, relockDelay: relockDelay);

  PinRecord _copy({
    LockScope? scope,
    RelockDelay? relockDelay,
    int? failures,
    DateTime? lastFailure,
  }) => PinRecord(
    salt: salt,
    iterations: iterations,
    hash: hash,
    scope: scope ?? this.scope,
    relockDelay: relockDelay ?? this.relockDelay,
    failures: failures ?? this.failures,
    lastFailure: lastFailure ?? this.lastFailure,
  );

  String toText() => jsonEncode({
    'salt': base64Encode(salt),
    'iterations': iterations,
    'hash': base64Encode(hash),
    'scope': scope.name,
    'relock': relockDelay.name,
    'failures': failures,
    'lastFailure': lastFailure.millisecondsSinceEpoch,
  });
}

/// Turns a PIN into the 32 bytes that are stored.
typedef PinHash = Future<Uint8List> Function(
  String pin,
  Uint8List salt,
  int iterations,
);

/// The hash that is stored, made in an isolate to keep the interface moving.
Future<Uint8List> hashPin(String pin, Uint8List salt, int iterations) =>
    compute((job) => pbkdf2(utf8.encode(job.$1), job.$2, job.$3, 32), (
      pin,
      salt,
      iterations,
    ));

/// PBKDF2-HMAC-SHA256 as in RFC 8018. Slow on purpose: call it in an isolate.
Uint8List pbkdf2(
  List<int> password,
  List<int> salt,
  int iterations,
  int length,
) {
  final mac = Hmac(sha256, password);
  final output = BytesBuilder();
  for (var index = 1; output.length < length; index++) {
    final number = ByteData(4)..setUint32(0, index);
    var round = mac.convert([...salt, ...number.buffer.asUint8List()]).bytes;
    final block = Uint8List.fromList(round);
    for (var i = 1; i < iterations; i++) {
      round = mac.convert(round).bytes;
      for (var j = 0; j < block.length; j++) {
        block[j] ^= round[j];
      }
    }
    output.add(block);
  }
  return Uint8List.sublistView(output.takeBytes(), 0, length);
}

/// Compares without stopping at the first difference, so the time taken says
/// nothing about how much was right.
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}
