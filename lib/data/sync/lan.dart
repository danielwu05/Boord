import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../commit.dart';
import '../store.dart';
import 'cloud.dart';
import 'vault.dart';

// Devices in the same network talk to each other directly. Both must hold the
// same key: the one made from the vault's for syncing, or from the code that
// one of them shows for pairing. Nothing readable is sent before that is sure.
//
//   asking device  -> "borrd1", the purpose, a nonce
//   answering one  -> a nonce
//
// The key and both nonces give one key for each direction, so a recording of an
// earlier talk is of no use. After that come messages: four bytes of length,
// then the encrypted content, whose place in the talk is authenticated.

/// Where borrd listens, if nothing else does.
const lanPort = 47213;

/// How another device was found.
typedef LanPlace = ({InternetAddress address, int port});

enum _Purpose { sync, pair }

const _magic = [0x62, 0x6f, 0x72, 0x72, 0x64, 0x31];
const _patience = Duration(seconds: 20);
const _mostBytes = 64 << 20;
const _commitsAtOnce = 3000;

const _gone = SyncException('The other device stopped answering.');

/// The key of a vault for talks between its devices.
Future<Uint8List> lanKey(Vault vault) => deriveKey(vault.key, 'lan');

/// A code to type on the other device: 12 characters, so that nobody can guess
/// it, also not later from a recording.
String newPairCode() {
  final random = Random.secure();
  String part() =>
      [for (var i = 0; i < 4; i++) _letters[random.nextInt(_letters.length)]]
          .join();
  return '${part()}-${part()}-${part()}';
}

/// Without those that look alike.
const _letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// The key that a code stands for, or null when it is not a whole code.
Future<Uint8List?> pairKey(String code) async {
  final plain = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (plain.length != 12 || plain.split('').any((c) => !_letters.contains(c))) {
    return null;
  }
  return compute(_stretchCode, plain);
}

Future<Uint8List> _stretchCode(String code) =>
    stretch(code, utf8.encode('borrd pairing 1'));

/// An encrypted talk with one device.
class _Talk {
  _Talk(this._socket, this._in, this._send, this._receive);

  final Socket _socket;
  final _Reader _in;
  final Uint8List _send, _receive;
  int _sent = 0, _received = 0;

  static Future<_Talk> ask(
    LanPlace place,
    _Purpose purpose,
    List<int> key,
  ) async {
    final Socket socket;
    try {
      socket = await Socket.connect(
        place.address,
        place.port,
        timeout: const Duration(seconds: 4),
      );
    } on IOException {
      throw const SyncException('The other device could not be reached.');
    }
    final reader = _Reader(socket);
    try {
      final nonce = randomBytes(32);
      socket.add([..._magic, purpose.index, ...nonce]);
      final other = await reader.take(32);
      return await _start(socket, reader, key, nonce, other, asks: true);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  static Future<_Talk> _start(
    Socket socket,
    _Reader reader,
    List<int> key,
    List<int> asking,
    List<int> answering, {
    required bool asks,
  }) async {
    final nonces = [...asking, ...answering];
    final there = await deriveKey(key, 'lan asking', nonces);
    final back = await deriveKey(key, 'lan answering', nonces);
    return _Talk(socket, reader, asks ? there : back, asks ? back : there);
  }

  Future<void> _write(Uint8List sealed) async {
    final length = ByteData(4)..setUint32(0, sealed.length);
    _socket
      ..add(length.buffer.asUint8List())
      ..add(sealed);
    try {
      await _socket.flush().timeout(const Duration(minutes: 1));
    } catch (_) {
      throw _gone;
    }
  }

  Future<void> say(Map<String, Object?> message) async => _write(
    await sealWith(_send, '${_sent++}', utf8.encode(jsonEncode(message))),
  );

  Future<Map<Object?, Object?>> hear() async {
    final bytes = await unsealWith(_receive, '${_received++}', await _next());
    if (bytes == null) {
      throw const SyncException('The other device has another code or key.');
    }
    return jsonDecode(utf8.decode(bytes)) as Map<Object?, Object?>;
  }

  Future<Uint8List> _next() async {
    final length = ByteData.sublistView(await _in.take(4)).getUint32(0);
    if (length > _mostBytes) throw const FormatException('Too long');
    return _in.take(length);
  }

  Future<void> sayCommits(List<Commit> commits) async =>
      _write(await compute(_sealPack, (_send, '${_sent++}', commits)));

  Future<List<Commit>> hearCommits() async {
    final sealed = await _next();
    final commits = await compute(_openPack, (
      _receive,
      '${_received++}',
      sealed,
    ));
    return commits ?? (throw const FormatException('Damaged'));
  }

  Future<void> close() async {
    try {
      await _socket.flush();
      await _socket.close();
    } catch (_) {
      // It is over either way.
    }
    _in.stop();
    _socket.destroy();
  }
}

Future<Uint8List> _sealPack((Uint8List, String, List<Commit>) work) =>
    sealWith(work.$1, work.$2, packCommits(work.$3));

Future<List<Commit>?> _openPack((Uint8List, String, Uint8List) work) async {
  final bytes = await unsealWith(work.$1, work.$2, work.$3);
  return bytes == null ? null : unpackCommits(bytes);
}

/// Takes a stream apart into pieces of a known length.
class _Reader {
  _Reader(Stream<Uint8List> stream) {
    _listener = stream.listen(
      (part) {
        _parts.add(part);
        _length += part.length;
        _wanted?.complete();
        _wanted = null;
        if (_length > 1 << 20) _listener.pause();
      },
      onError: (_) => _end(),
      onDone: _end,
    );
  }

  late final StreamSubscription<Uint8List> _listener;
  final _parts = <Uint8List>[];
  int _length = 0;
  bool _ended = false;
  Completer<void>? _wanted;

  void _end() {
    _ended = true;
    _wanted?.complete();
    _wanted = null;
  }

  void stop() => unawaited(_listener.cancel());

  Future<Uint8List> take(int length) async {
    final result = Uint8List(length);
    var filled = 0;
    while (filled < length) {
      if (_parts.isEmpty) {
        if (_ended) throw _gone;
        if (_listener.isPaused) _listener.resume();
        await (_wanted = Completer()).future.timeout(
          _patience,
          onTimeout: () => throw _gone,
        );
        continue;
      }
      final part = _parts.first;
      final count = min(part.length, length - filled);
      result.setRange(filled, filled + count, part);
      filled += count;
      _length -= count;
      if (count == part.length) {
        _parts.removeAt(0);
      } else {
        _parts[0] = Uint8List.sublistView(part, count);
      }
    }
    return result;
  }
}

/// A short sum of the ids in each of 256 groups, to see where two devices
/// differ without sending every id.
List<String> _sums(List<List<String>> groups) => [
  for (final group in groups)
    group.isEmpty
        ? ''
        : sha256
              .convert(utf8.encode((group..sort()).join()))
              .toString()
              .substring(0, 16),
];

List<List<String>> _groups(List<String> ids) {
  final groups = List.generate(256, (_) => <String>[]);
  for (final id in ids) {
    groups[int.parse(id.substring(0, 2), radix: 16)].add(id);
  }
  return groups;
}

/// What came of a talk with another device.
typedef LanResult = ({DeviceInfo device, int? port, int received, int sent});

/// Syncs with the device at [place]. [me] has the time of this sync, and [port]
/// is where this device listens, if it does.
Future<LanResult> askToSync(
  Store store,
  List<int> key,
  LanPlace place,
  DeviceInfo me, {
  int? port,
}) => _polite(() async {
  final talk = await _Talk.ask(place, _Purpose.sync, key);
  try {
    final groups = _groups(store.commitIds());
    await talk.say({'me': me.toJson(), 'port': port, 'sums': _sums(groups)});
    final answer = await talk.hear();
    final device = DeviceInfo.fromJson(answer['me'])!;
    final theirs = answer['groups']! as Map;
    final wanted = <String>[], missing = <String>[];
    theirs.forEach((group, ids) {
      final here = groups[int.parse(group as String)].toSet();
      final there = {for (final id in ids as List) _id(id)};
      wanted.addAll(there.difference(here));
      missing.addAll(here.difference(there));
    });
    await talk.say({'want': wanted, 'send': missing.length});
    await _sendAll(talk, store, missing);
    final received = await _receiveAll(talk, store, wanted.length);
    return (
      device: device,
      port: answer['port'] as int?,
      received: received,
      sent: missing.length,
    );
  } finally {
    await talk.close();
  }
});

String _id(Object? id) => id is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(id)
    ? id
    : throw const FormatException('Not an id');

Future<LanResult> _answerSync(
  _Talk talk,
  Store store,
  DeviceInfo me,
  int port,
) async {
  final hello = await talk.hear();
  final device = DeviceInfo.fromJson(hello['me'])!;
  final sums = hello['sums']! as List;
  final groups = _groups(store.commitIds());
  final own = _sums(groups);
  await talk.say({
    'me': me.toJson(),
    'port': port,
    'groups': {
      for (var i = 0; i < 256; i++)
        if (own[i] != sums[i]) '$i': groups[i],
    },
  });
  final ask = await talk.hear();
  final wanted = [for (final id in ask['want']! as List) _id(id)];
  final received = await _receiveAll(talk, store, ask['send']! as int);
  await _sendAll(talk, store, wanted);
  return (
    device: device,
    port: hello['port'] as int?,
    received: received,
    sent: wanted.length,
  );
}

Future<void> _sendAll(_Talk talk, Store store, List<String> ids) async {
  for (var i = 0; i < ids.length; i += _commitsAtOnce) {
    final part = ids.sublist(i, min(i + _commitsAtOnce, ids.length));
    final commits = store.commitsWith(part);
    if (commits.length != part.length) throw const FormatException('Unknown');
    await talk.sayCommits(commits);
  }
}

Future<int> _receiveAll(_Talk talk, Store store, int count) async {
  var added = 0;
  for (var got = 0; got < count;) {
    final commits = await talk.hearCommits();
    if (commits.isEmpty) throw const FormatException('Empty');
    got += commits.length;
    added += await addCommits(store, commits);
  }
  return added;
}

/// Turns errors of the network, and answers that make no sense, into ones that
/// can be shown.
Future<T> _polite<T>(Future<T> Function() work) async {
  try {
    return await work();
  } on SyncException {
    rethrow;
  } on IOException {
    throw _gone;
  } catch (_) {
    throw const SyncException(
      'The devices did not understand each other. Is borrd up to date on both?',
    );
  }
}

/// Gets the set-up from the device that shows a code, whose key is [key].
Future<(Map<Object?, Object?> setUp, DeviceInfo from, int? port)> askToPair(
  List<int> key,
  LanPlace place,
  DeviceInfo me,
) => _polite(() async {
  final talk = await _Talk.ask(place, _Purpose.pair, key);
  try {
    await talk.say({'me': me.toJson()});
    final answer = await talk.hear();
    return (
      answer['setUp']! as Map<Object?, Object?>,
      DeviceInfo.fromJson(answer['me'])!,
      answer['port'] as int?,
    );
  } on SyncException catch (error) {
    // It hangs up when it cannot read what was said.
    throw identical(error, _gone)
        ? const SyncException(
            'The other device did not accept the code. Look at it again, or '
            'get a new one there.',
          )
        : error;
  } finally {
    await talk.close();
  }
});

/// Answers other devices for as long as it is open.
class LanServer {
  LanServer._(this._server, this._finder, this._key, this._store, this._me);

  final ServerSocket _server;
  final RawDatagramSocket? _finder;
  final Uint8List _key;
  final Store _store;
  final DeviceInfo Function() _me;

  /// Told of each sync that another device asked for.
  void Function(LanResult result, InternetAddress from)? onSynced;

  _Offer? _offer;
  int _talks = 0;

  int get port => _server.port;

  @visibleForTesting
  int? get finderPort => _finder?.port;

  /// Throws a [SyncException] when the system does not allow it.
  static Future<LanServer> open({
    required Uint8List key,
    required Store store,
    required DeviceInfo Function() me,
    InternetAddress? address,
    int port = lanPort,
  }) async {
    final on = address ?? InternetAddress.anyIPv4;
    ServerSocket server;
    try {
      try {
        server = await ServerSocket.bind(on, port);
      } on SocketException {
        // Another window or user has it. Others find this one by asking.
        server = await ServerSocket.bind(on, 0);
      }
    } on IOException {
      throw const SyncException(
        'The system does not let borrd use the network.',
      );
    }
    RawDatagramSocket? finder;
    try {
      finder = await RawDatagramSocket.bind(
        on,
        port == 0 ? server.port : port,
        reuseAddress: true,
      );
    } on IOException {
      finder = null; // Devices that know the address still find it.
    }
    final result = LanServer._(server, finder, key, store, me);
    server.listen((socket) => unawaited(result._answer(socket)));
    finder?.listen((_) => result._beFound(), onError: (_) {});
    return result;
  }

  /// Lets one device have [setUp] when it knows the code of [key].
  void offer(
    List<int> key,
    Map<String, Object?> setUp,
    void Function(DeviceInfo) onPaired,
  ) => _offer = _Offer(Uint8List.fromList(key), setUp, onPaired);

  void endOffer() => _offer = null;

  Future<void> close() async {
    _offer = null;
    _finder?.close();
    await _server.close();
  }

  Future<void> _answer(Socket socket) async {
    if (_talks >= 8) return socket.destroy();
    final InternetAddress from;
    try {
      from = socket.remoteAddress;
    } on SocketException {
      return socket.destroy(); // Gone already.
    }
    _talks++;
    final reader = _Reader(socket);
    try {
      final start = await reader.take(_magic.length + 1 + 32);
      if (!listEquals(start.sublist(0, _magic.length), _magic)) return;
      final purpose = start[_magic.length];
      final asking = start.sublist(_magic.length + 1);
      final answering = randomBytes(32);
      final offer = _offer;
      final Uint8List key;
      if (purpose == _Purpose.sync.index) {
        key = _key;
      } else if (purpose == _Purpose.pair.index && offer != null) {
        // Counted before the code is known to be right.
        if (--offer.tries < 0) return;
        key = offer.key;
      } else {
        return;
      }
      socket.add(answering);
      final talk = await _Talk._start(
        socket,
        reader,
        key,
        asking,
        answering,
        asks: false,
      );
      if (purpose == _Purpose.sync.index) {
        final result = await _answerSync(talk, _store, _me(), port);
        await talk.close();
        onSynced?.call(result, from);
      } else {
        final hello = await talk.hear();
        final device = DeviceInfo.fromJson(hello['me'])!;
        if (!identical(_offer, offer)) return;
        _offer = null; // For one device only.
        await talk.say({
          'setUp': offer!.setUp,
          'me': _me().toJson(),
          'port': port,
        });
        await talk.close();
        offer.onPaired(device);
      }
    } catch (_) {
      // Someone without the key, or a connection that broke. The other device
      // says so, and both try again later.
    } finally {
      reader.stop();
      socket.destroy();
      _talks--;
    }
  }

  void _beFound() {
    final asked = _finder?.receive();
    if (asked == null || asked.data.length != 38) return;
    final data = asked.data;
    if (!listEquals(data.sublist(0, 6), _magic)) return;
    final nonce = data.sublist(6, 22);
    for (final key in [_key, ?_offer?.key]) {
      if (!listEquals(data.sublist(22), _tag(key, 'find', nonce))) continue;
      final answer = BytesBuilder()
        ..add(_magic)
        ..add(_tag(key, 'here $port', nonce))
        ..add([port >> 8, port & 0xff]);
      try {
        _finder!.send(answer.takeBytes(), asked.address, asked.port);
      } on IOException {
        return;
      }
    }
  }
}

class _Offer {
  _Offer(this.key, this.setUp, this.onPaired);

  final Uint8List key;
  final Map<String, Object?> setUp;
  final void Function(DeviceInfo) onPaired;
  int tries = 5;
}

List<int> _tag(List<int> key, String what, List<int> nonce) => Hmac(
  sha256,
  key,
).convert([...utf8.encode(what), ...nonce]).bytes.sublist(0, 16);

/// Asks the local network who has [key]. Others learn nothing from it but that
/// borrd is there. [to] is every device, except in tests.
Future<List<LanPlace>> findOnLan(
  List<int> key, {
  InternetAddress? to,
  int port = lanPort,
  int? exceptPort,
  Duration wait = const Duration(milliseconds: 1500),
}) async {
  final found = <String, LanPlace>{};
  RawDatagramSocket? socket;
  try {
    final own = {
      for (final net in await NetworkInterface.list())
        for (final address in net.addresses) address.address,
    };
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final nonce = randomBytes(16);
    socket.listen((_) {
      final answer = socket?.receive();
      if (answer == null || answer.data.length != 24) return;
      final data = answer.data;
      final there = data[22] << 8 | data[23];
      if (!listEquals(data.sublist(0, 6), _magic) ||
          !listEquals(data.sublist(6, 22), _tag(key, 'here $there', nonce))) {
        return;
      }
      if (there == exceptPort && own.contains(answer.address.address)) return;
      found['${answer.address.address} $there'] = (
        address: answer.address,
        port: there,
      );
    }, onError: (_) {});
    final question = [..._magic, ...nonce, ..._tag(key, 'find', nonce)];
    for (var i = 0; i < 2; i++) {
      socket.send(question, to ?? InternetAddress('255.255.255.255'), port);
      await Future<void>.delayed(wait ~/ 2);
    }
  } on IOException {
    // The system or the network does not allow it.
  } finally {
    socket?.close();
  }
  return found.values.toList();
}

/// Where to reach this device from others in the network.
Future<List<String>> lanAddresses() async {
  try {
    return [
      for (final net in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      ))
        for (final address in net.addresses)
          if (!address.isLoopback && !address.isLinkLocal) address.address,
    ];
  } on IOException {
    return const [];
  }
}
