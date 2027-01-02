import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../commit.dart';
import '../store.dart';
import 'vault.dart';

/// A folder on a server. Its methods throw when the server cannot do it.
abstract class SyncFolder {
  /// The names of the files in it. Makes the folder when it is missing.
  Future<Set<String>> list();

  /// Null when there is no such file.
  Future<Uint8List?> read(String name);

  /// Replaces a file that is there, unless [onlyNew]: then it gives false.
  Future<bool> write(String name, Uint8List bytes, {bool onlyNew = false});

  /// Not an error when it is gone already.
  Future<void> delete(String name);
}

/// What one device says about itself.
class DeviceInfo {
  const DeviceInfo({required this.id, required this.name, required this.at});

  final String id, name;

  /// When it synced last.
  final DateTime at;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'at': at.toUtc().toIso8601String(),
  };

  /// Null when [json] is damaged.
  static DeviceInfo? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'at': final String at,
    }) {
      final time = DateTime.tryParse(at);
      if (time != null && id.isNotEmpty) {
        return DeviceInfo(
          id: id,
          name: name.length > 60 ? name.substring(0, 60) : name,
          at: time.toLocal(),
        );
      }
    }
    return null;
  }
}

/// What a sync did.
class CloudResult {
  const CloudResult({
    required this.received,
    required this.sent,
    required this.devices,
    required this.unreadable,
  });

  final int received, sent;
  final List<DeviceInfo> devices;

  /// Files that could not be opened. They are tried again the next time.
  final int unreadable;
}

const vaultFile = 'vault.json';

/// Keeps a [Store] and an encrypted folder alike.
///
/// Each device adds files with commits and never changes or removes those of
/// another, so devices cannot get in each other's way. A file is named after
/// the device, its level and a number. Once a device has [_most] files of one
/// level, it joins them into one of the next, so there are never many.
///
/// The store remembers which file holds which commit. What is in no file goes
/// up, also after files were lost.
class CloudSync {
  CloudSync(this._store, this._vault, this._folder);

  final Store _store;
  final Vault _vault;
  final SyncFolder _folder;

  static const _most = 12;

  /// Commits in one file, and so held in memory at once.
  static const _commitsInFile = 4000;

  static final _name = RegExp(r'^c-([0-9a-f]{12})-(\d{1,2})-(\d{1,9})\.borrd$');
  static final _deviceName = RegExp(r'^d-[0-9a-f]{12}\.borrd$');

  String get _me {
    final hex = _store.device.toLowerCase().replaceAll(RegExp('[^0-9a-f]'), '');
    return hex.padRight(12, '0').substring(0, 12);
  }

  /// Receives first, so a device that stops halfway has lost nothing.
  Future<CloudResult> run(DeviceInfo me) async {
    final names = await _folder.list();
    final files = names.where(_name.hasMatch).toSet();
    _store.keepSyncedFiles(_vault.id, files);

    var received = 0, unreadable = 0;
    final known = _store.syncedFiles(_vault.id);
    for (final name in files.difference(known).toList()..sort()) {
      final bytes = await _folder.read(name);
      if (bytes == null) continue; // Joined into another meanwhile.
      List<Commit>? commits;
      try {
        commits = await _vault.unsealCommits(name, bytes);
      } on FormatException {
        commits = null;
      }
      if (commits == null) {
        unreadable++;
        // An upload of this device that stopped halfway.
        if (_name.firstMatch(name)![1] == _me) await _folder.delete(name);
        continue;
      }
      received += await addCommits(_store, commits);
      _store.addSyncedFile(_vault.id, name, [for (final c in commits) c.id]);
    }

    var sent = 0;
    var number = files.fold(0, (most, name) {
      final match = _name.firstMatch(name)!;
      return match[1] == _me ? max(most, int.parse(match[3]!)) : most;
    });
    Future<String> send(int level, List<Commit> commits) async {
      while (true) {
        final name = 'c-$_me-$level-${++number}.borrd';
        final sealed = await _vault.sealCommits(name, commits);
        if (!await _folder.write(name, sealed, onlyNew: true)) continue;
        _store.addSyncedFile(_vault.id, name, [for (final c in commits) c.id]);
        files.add(name);
        return name;
      }
    }

    final missing = _store.unsyncedIds(_vault.id);
    for (var i = 0; i < missing.length; i += _commitsInFile) {
      final part = missing.sublist(i, min(i + _commitsInFile, missing.length));
      await send(part.length < 200 ? 0 : 1, _store.commitsWith(part));
      sent += part.length;
    }
    await _join(files, send);

    final own = 'd-$_me.borrd';
    await _folder.write(
      own,
      await _vault.seal(own, utf8.encode(jsonEncode(me.toJson()))),
    );
    final devices = <DeviceInfo>[me];
    for (final name in names.where(_deviceName.hasMatch)) {
      if (name == own) continue;
      final bytes = await _folder.read(name);
      final text = bytes == null ? null : await _vault.unseal(name, bytes);
      if (text == null) continue;
      try {
        final device = DeviceInfo.fromJson(jsonDecode(utf8.decode(text)));
        if (device != null) devices.add(device);
      } on FormatException {
        continue;
      }
    }
    return CloudResult(
      received: received,
      sent: sent,
      devices: devices,
      unreadable: unreadable,
    );
  }

  Future<void> _join(
    Set<String> files,
    Future<String> Function(int level, List<Commit> commits) send,
  ) async {
    final levels = <int, List<String>>{};
    for (final name in files) {
      final match = _name.firstMatch(name)!;
      if (match[1] != _me) continue;
      (levels[int.parse(match[2]!)] ??= []).add(name);
    }
    for (final MapEntry(key: level, value: names) in levels.entries) {
      if (names.length < _most) continue;
      // The smallest first, until the new file is big enough.
      final sizes = {
        for (final name in names) name: _store.syncedIn(_vault.id, name),
      };
      names.sort((a, b) => sizes[a]!.length - sizes[b]!.length);
      final ids = <String>{}, joined = <String>[];
      for (final name in names) {
        if (ids.length + sizes[name]!.length > _commitsInFile * 2) break;
        ids.addAll(sizes[name]!);
        joined.add(name);
      }
      if (joined.length < 2) continue;
      await send(level + 1, _store.commitsWith(ids.toList()));
      // Only now, so that every commit is always in some file.
      for (final name in joined) {
        await _folder.delete(name);
        _store.forgetSyncedFile(_vault.id, name);
      }
    }
  }
}

/// Adds commits from another device in steps, so that the interface stays
/// usable. Gives how many were new.
Future<int> addCommits(Store store, List<Commit> commits) async {
  const step = 500;
  final before = store.commitCount;
  for (var i = 0; i < commits.length; i += step) {
    store.applyRemote(commits.sublist(i, min(i + step, commits.length)));
    if (i + step < commits.length) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }
  return store.commitCount - before;
}
