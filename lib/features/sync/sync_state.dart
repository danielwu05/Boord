import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/store.dart';
import '../../data/sync/cloud.dart';
import '../../data/sync/lan.dart';
import '../../data/sync/vault.dart';
import '../../data/sync/webdav.dart';
import '../../platform/device_name.dart';
import '../../platform/secure_store.dart';
import '../../platform/web.dart';
import '../../shell/lock_providers.dart';

/// The local network. Tests replace it.
final lanProvider = Provider<Lan>((ref) => const Lan());

class Lan {
  const Lan();

  Future<LanServer> open({
    required Uint8List key,
    required Store store,
    required DeviceInfo Function() me,
  }) => LanServer.open(key: key, store: store, me: me);

  Future<List<LanPlace>> find(List<int> key, {int? exceptPort}) =>
      findOnLan(key, exceptPort: exceptPort);

  Future<List<String>> addresses() => lanAddresses();
}

/// Another device that syncs with this one.
@immutable
class OtherDevice {
  const OtherDevice({
    required this.info,
    this.byServer = false,
    this.byLan = false,
    this.address,
    this.port,
  });

  final DeviceInfo info;

  /// How they met.
  final bool byServer, byLan;

  /// Where it was in the local network the last time.
  final String? address;
  final int? port;

  /// What is newly known comes from [other].
  OtherDevice join(OtherDevice other) => OtherDevice(
    info: other.info.at.isBefore(info.at) ? info : other.info,
    byServer: byServer || other.byServer,
    byLan: byLan || other.byLan,
    address: other.address ?? address,
    port: other.port ?? port,
  );

  Map<String, Object?> toJson() => {
    ...info.toJson(),
    'server': byServer,
    'lan': byLan,
    'address': address,
    'port': port,
  };

  static OtherDevice? fromJson(Object? json) {
    final info = DeviceInfo.fromJson(json);
    if (info == null) return null;
    final map = json! as Map;
    return OtherDevice(
      info: info,
      byServer: map['server'] == true,
      byLan: map['lan'] == true,
      address: map['address'] as String?,
      port: map['port'] as int?,
    );
  }
}

/// How syncing is going on this device. None of it is synced.
@immutable
class SyncState {
  const SyncState({
    this.isOn = false,
    this.isWorking = false,
    this.serverAddress,
    this.name = '',
    this.lastAt,
    this.problem,
    this.waiting = 0,
    this.devices = const [],
    this.auto = true,
    this.lan = true,
  });

  final bool isOn, isWorking;

  /// Null without a server.
  final String? serverAddress;

  /// What others call this device.
  final String name;

  /// When it last worked.
  final DateTime? lastAt;

  /// Why the last try failed.
  final String? problem;

  /// How many changes did not get to the server yet, as of the last failure.
  final int waiting;
  final List<OtherDevice> devices;

  /// Sync without being asked, and use the local network.
  final bool auto, lan;

  SyncState copyWith({
    bool? isOn,
    bool? isWorking,
    String? Function()? serverAddress,
    String? name,
    DateTime? lastAt,
    String? Function()? problem,
    int? waiting,
    List<OtherDevice>? devices,
    bool? auto,
    bool? lan,
  }) => SyncState(
    isOn: isOn ?? this.isOn,
    isWorking: isWorking ?? this.isWorking,
    serverAddress: serverAddress == null ? this.serverAddress : serverAddress(),
    name: name ?? this.name,
    lastAt: lastAt ?? this.lastAt,
    problem: problem == null ? this.problem : problem(),
    waiting: waiting ?? this.waiting,
    devices: devices ?? this.devices,
    auto: auto ?? this.auto,
    lan: lan ?? this.lan,
  );

  Map<String, Object?> toJson() => {
    'on': isOn,
    'server': serverAddress,
    'name': name,
    'at': lastAt?.toUtc().toIso8601String(),
    'devices': [for (final device in devices) device.toJson()],
    'auto': auto,
    'lan': lan,
  };

  factory SyncState.fromJson(Map<Object?, Object?> json) => SyncState(
    isOn: json['on'] == true,
    serverAddress: json['server'] as String?,
    name: json['name'] as String? ?? '',
    lastAt: DateTime.tryParse(json['at'] as String? ?? '')?.toLocal(),
    devices: [
      for (final device in json['devices'] as List? ?? const [])
        ?OtherDevice.fromJson(device),
    ],
    auto: json['auto'] != false,
    lan: json['lan'] != false,
  );
}

final syncProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

/// Keeps this device alike with the others: through a WebDAV server, the local
/// network, or both.
///
/// The key and the login are in the secure store of the device. Everything
/// else it remembers is in the store, as values of this device.
class SyncController extends Notifier<SyncState> {
  static const _key = 'sync';
  static const pairingTime = Duration(minutes: 10);

  /// After a change, so that several in a row go together.
  static const _rest = Duration(seconds: 15);

  Vault? _vault;
  WebDavLogin? _login;
  LanServer? _server;
  Uint8List? _lanKey;
  Timer? _soon, _offerEnd;
  DateTime? _searched;
  int _seenCommits = 0;
  Future<void>? _running;

  /// Counts set-ups, so that work of an earlier one has no say any more.
  int _round = 0;

  Store get _store => ref.read(storeProvider);
  SecureStore get _secrets => ref.read(secureStoreProvider);
  DateTime _now() => ref.read(clockProvider).now();

  DeviceInfo _me() =>
      DeviceInfo(id: _store.device, name: state.name, at: _now());

  @override
  SyncState build() {
    final store = ref.watch(storeProvider);
    _vault = null;
    _login = null;
    final changes = store.changes.listen((_) => _syncSoon());
    ref.onDispose(() {
      _round++;
      _soon?.cancel();
      _offerEnd?.cancel();
      unawaited(changes.cancel());
      unawaited(_server?.close());
      _server = null;
    });
    var stored = const SyncState();
    try {
      if (store.deviceValue(_key) case final text?) {
        stored = SyncState.fromJson(jsonDecode(text) as Map);
      }
    } catch (_) {
      // Only what can be found out again.
    }
    return stored.name.isEmpty
        ? stored.copyWith(name: systemDeviceName())
        : stored;
  }

  void _set(SyncState next) {
    if (!ref.mounted) return;
    state = next;
    try {
      _store.setDeviceValue(_key, jsonEncode(next.toJson()));
    } catch (_) {
      // Syncing matters more than remembering when.
    }
  }

  // ---- Setting up ----

  WebDavFolder _folder(WebDavLogin login) =>
      WebDavFolder(ref.read(webProvider), login);

  /// Starts to sync, or joins what another device started at [login]. Throws a
  /// [SyncException] or a [WebException].
  Future<void> setUp(String passphrase, [WebDavLogin? login]) async {
    final Vault vault;
    if (login == null) {
      vault = await Vault.create(passphrase);
    } else {
      final folder = _folder(login);
      await folder.list();
      final there = await folder.read(vaultFile);
      if (there != null) {
        vault = await Vault.open(there, passphrase);
      } else {
        final made = await Vault.create(passphrase);
        final isFirst = await folder.write(
          vaultFile,
          await made.describe(),
          onlyNew: true,
        );
        vault = isFirst
            ? made
            : await Vault.open((await folder.read(vaultFile))!, passphrase);
      }
    }
    await _begin(vault, login);
  }

  /// Uses another server, or none.
  Future<void> setServer(WebDavLogin? login) async {
    final vault = _vault;
    if (vault == null) return;
    if (login != null) {
      final folder = _folder(login);
      await folder.list();
      var there = await folder.read(vaultFile);
      if (there == null) {
        await folder.write(vaultFile, await vault.describe(), onlyNew: true);
        there = (await folder.read(vaultFile))!;
      }
      if (Vault.idIn(there) != vault.id) {
        throw const SyncException(
          'Another set-up of borrd uses this folder. To join it, stop syncing '
          'on this device first and set it up again with that passphrase.',
        );
      }
    }
    await _begin(vault, login);
  }

  Future<void> _begin(Vault vault, WebDavLogin? login) async {
    try {
      await _secrets.write(
        _key,
        jsonEncode({'vault': vault.toJson(), 'server': login?.toJson()}),
      );
    } on SecureStoreException catch (error) {
      throw SyncException('${error.message} Nothing was set up.');
    }
    if (!ref.mounted) return;
    _round++;
    _vault = vault;
    _login = login;
    _lanKey = null;
    await _closeServer();
    _set(
      state.copyWith(
        isOn: true,
        serverAddress: () => login?.address,
        problem: () => null,
        waiting: 0,
      ),
    );
    unawaited(sync());
  }

  /// Joins the devices of the one that shows [code]. [address] is for networks
  /// where it cannot be found.
  Future<void> join(String code, String address) async {
    final key = await pairKey(code);
    if (key == null) {
      throw const SyncException('The code has 12 letters and digits.');
    }
    final List<LanPlace> places;
    if (address.trim().isEmpty) {
      places = await ref.read(lanProvider).find(key);
      if (places.isEmpty) {
        throw const SyncException(
          'No device with this code was found. Are both in the same network, '
          'and does the other one still show the code? If so, type its '
          'address too.',
        );
      }
    } else {
      places = [_place(address)];
    }
    final (setUp, from, port) = await askToPair(key, places.first, _me());
    final Vault vault;
    final WebDavLogin? login;
    try {
      vault = Vault.fromJson(setUp['vault']! as Map);
      login = switch (setUp['server']) {
        final Map<Object?, Object?> json => WebDavLogin.fromJson(json),
        _ => null,
      };
    } catch (_) {
      throw const SyncException(
        'The other device has another version of borrd. Update both.',
      );
    }
    _meet([
      OtherDevice(
        info: from,
        byLan: true,
        address: places.first.address.address,
        port: port,
      ),
    ]);
    await _begin(vault, login);
  }

  static LanPlace _place(String text) {
    final parts = text.trim().split(':');
    final address = InternetAddress.tryParse(parts.first);
    final port = parts.length == 1 ? lanPort : int.tryParse(parts.last);
    if (address == null ||
        parts.length > 2 ||
        port == null ||
        port < 1 ||
        port > 65535) {
      throw const SyncException(
        'The address looks like 192.168.1.20, as the other device shows it.',
      );
    }
    return (address: address, port: port);
  }

  /// Lets another device join with the code this gives, and says where this
  /// one is. [onPaired] gets its name.
  Future<({String code, List<String> addresses})> offer(
    void Function(String name) onPaired,
  ) async {
    if (!state.lan) setLan(true);
    await _ready();
    final server = await _openServer();
    final code = newPairCode();
    final key = (await pairKey(code))!;
    server.offer(key, {'vault': _vault!.toJson(), 'server': _login?.toJson()}, (
      device,
    ) {
      _meet([OtherDevice(info: device, byLan: true)]);
      onPaired(device.name);
    });
    _offerEnd?.cancel();
    _offerEnd = Timer(pairingTime, endOffer);
    final addresses = await ref.read(lanProvider).addresses();
    return (
      code: code,
      addresses: [
        for (final address in addresses)
          server.port == lanPort ? address : '$address:${server.port}',
      ],
    );
  }

  void endOffer() {
    _offerEnd?.cancel();
    _server?.endOffer();
  }

  /// Forgets the key. The data stays, here and elsewhere.
  Future<void> stop() async {
    _round++;
    try {
      await _secrets.write(_key, null);
    } on SecureStoreException catch (error) {
      throw SyncException(error.message);
    }
    if (!ref.mounted) return;
    _vault = null;
    _login = null;
    _lanKey = null;
    _soon?.cancel();
    endOffer();
    await _closeServer();
    _set(SyncState(name: state.name));
  }

  void rename(String name) {
    final short = name.trim();
    if (short.isEmpty) return;
    _set(
      state.copyWith(name: short.length > 60 ? short.substring(0, 60) : short),
    );
  }

  void setAuto(bool on) => _set(state.copyWith(auto: on));

  void setLan(bool on) {
    _set(state.copyWith(lan: on));
    unawaited(on ? sync() : _closeServer());
  }

  // ---- Syncing ----

  /// Reads the key, once.
  Future<void> _ready() async {
    if (_vault != null) return;
    final round = _round;
    final String? text;
    try {
      text = await _secrets.read(_key);
    } on SecureStoreException catch (error) {
      throw SyncException(error.message);
    }
    if (round != _round) return;
    try {
      final json = jsonDecode(text!) as Map;
      _login = switch (json['server']) {
        final Map<Object?, Object?> login => WebDavLogin.fromJson(login),
        _ => null,
      };
      _vault = Vault.fromJson(json['vault'] as Map);
    } catch (_) {
      throw const SyncException(
        'This device lost the key for syncing. Stop syncing here, then set it '
        'up again. Your data is safe.',
      );
    }
  }

  Future<Uint8List> _keyForLan() async => _lanKey ??= await lanKey(_vault!);

  Future<LanServer> _openServer() async {
    if (_server case final server?) return server;
    final round = _round;
    final server = await ref
        .read(lanProvider)
        .open(key: await _keyForLan(), store: _store, me: _me);
    if (round != _round || _server != null || !ref.mounted) {
      await server.close();
      return _server ?? (throw const SyncException('Try again.'));
    }
    server.onSynced = (result, from) {
      if (!ref.mounted || _server != server) return;
      _seenCommits = _store.commitCount;
      _met(result, from);
      _set(state.copyWith(lastAt: _now()));
    };
    return _server = server;
  }

  Future<void> _closeServer() async {
    final server = _server;
    _server = null;
    await server?.close();
  }

  void _met(LanResult result, InternetAddress from) => _meet([
    OtherDevice(
      info: result.device,
      byLan: true,
      address: from.address,
      port: result.port,
    ),
  ]);

  void _meet(List<OtherDevice> devices) {
    if (!ref.mounted) return;
    final all = {for (final device in state.devices) device.info.id: device};
    for (final device in devices) {
      final id = device.info.id;
      if (id == _store.device) continue;
      all[id] = all[id]?.join(device) ?? device;
    }
    _set(
      state.copyWith(
        devices: all.values.toList()
          ..sort((a, b) => b.info.at.compareTo(a.info.at)),
      ),
    );
  }

  /// For `FeatureModule.wake`.
  void wake() {
    if (state.isOn && state.auto) unawaited(sync());
  }

  void _syncSoon() {
    if (!state.isOn || !state.auto || _running != null) return;
    _soon?.cancel();
    _soon = Timer(_rest, () {
      // What came from others does not go back.
      if (_store.commitCount != _seenCommits) unawaited(sync());
    });
  }

  /// Syncs with everyone it can reach. Never throws: the state says how it
  /// went. [all] also looks for devices that have another address now.
  Future<void> sync({bool all = false}) async {
    if (!state.isOn) return;
    while (_running != null) {
      await _running;
    }
    if (!ref.mounted || !state.isOn) return;
    _soon?.cancel();
    final done = Completer<void>();
    _running = done.future;
    final round = _round;
    state = state.copyWith(isWorking: true);
    String? problem;
    var waiting = 0;
    var worked = false;
    try {
      await _ready();
      if (_login case final login?) {
        try {
          final result = await CloudSync(
            _store,
            _vault!,
            _folder(login),
          ).run(_me());
          if (round == _round) {
            _meet([
              for (final device in result.devices)
                OtherDevice(info: device, byServer: true),
            ]);
          }
          worked = true;
          if (result.unreadable > 0) {
            problem =
                'Some files on the server cannot be read. borrd tries them '
                'again the next time.';
          }
        } on SyncException catch (error) {
          problem = error.message;
        } on WebException catch (error) {
          problem = error.message;
        }
        if (!worked && round == _round) {
          waiting = _store.unsyncedIds(_vault!.id).length;
        }
      }
      if (round == _round && state.lan) {
        try {
          if (await _syncLan(round, all: all)) worked = true;
        } on SyncException catch (error) {
          problem ??= error.message;
        }
      }
    } on SyncException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'Something went wrong. borrd tries again later.';
    }
    _running = null;
    done.complete();
    if (!ref.mounted || round != _round) {
      if (ref.mounted) state = state.copyWith(isWorking: false);
      return;
    }
    _seenCommits = _store.commitCount;
    _set(
      state.copyWith(
        isWorking: false,
        problem: () => problem,
        waiting: waiting,
        lastAt: worked ? _now() : null,
      ),
    );
  }

  /// Whether another device answered.
  Future<bool> _syncLan(int round, {required bool all}) async {
    final server = await _openServer();
    final key = await _keyForLan();
    final tried = <String>{};
    var answered = false;
    Future<void> ask(LanPlace place) async {
      if (round != _round ||
          !tried.add('${place.address.address} ${place.port}')) {
        return;
      }
      try {
        _met(
          await askToSync(_store, key, place, _me(), port: server.port),
          place.address,
        );
        answered = true;
      } on SyncException {
        // It is closed, or somewhere else.
      }
    }

    await Future.wait([
      for (final device in state.devices)
        if ((device.address, device.port) case (final address?, final port?))
          if (InternetAddress.tryParse(address) case final address?)
            ask((address: address, port: port)),
    ]);
    final now = _now();
    final last = _searched;
    if (all || last == null || now.difference(last) >= _searchEvery) {
      _searched = now;
      final found = await ref
          .read(lanProvider)
          .find(key, exceptPort: server.port);
      // One after the other, so that the second has what the first brought.
      for (final place in found) {
        await ask(place);
      }
    }
    return answered;
  }

  static const _searchEvery = Duration(minutes: 5);
}
