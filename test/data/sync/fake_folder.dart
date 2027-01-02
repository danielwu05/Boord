import 'dart:typed_data';

import 'package:borrd/data/sync/cloud.dart';
import 'package:borrd/data/sync/vault.dart';

class FakeFolder implements SyncFolder {
  final files = <String, Uint8List>{};

  /// How many more calls work, if that is limited.
  int? left;

  void _call() {
    if (left case final calls?) {
      if (calls == 0) throw const SyncException('Offline');
      left = calls - 1;
    }
  }

  @override
  Future<Set<String>> list() async {
    _call();
    return files.keys.toSet();
  }

  @override
  Future<Uint8List?> read(String name) async {
    _call();
    return files[name];
  }

  @override
  Future<bool> write(
    String name,
    Uint8List bytes, {
    bool onlyNew = false,
  }) async {
    _call();
    if (onlyNew && files.containsKey(name)) return false;
    files[name] = bytes;
    return true;
  }

  @override
  Future<void> delete(String name) async {
    _call();
    files.remove(name);
  }
}
