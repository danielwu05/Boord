import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

final bookFilesProvider = Provider<BookFiles>((ref) => FolderBookFiles());

/// The files of the books on this device, each under a name of its own.
abstract class BookFiles {
  /// The names of all files there are.
  Future<Set<String>> names();

  /// Throws a [FileSystemException], such as when the disk is full.
  Future<void> write(String name, Uint8List bytes);

  Future<Uint8List> read(String name);

  /// For what opens a file by itself.
  Future<String> path(String name);

  /// Does nothing when there is no such file.
  Future<void> delete(String name);
}

class FolderBookFiles implements BookFiles {
  FolderBookFiles([this._parent = getApplicationSupportDirectory]);

  final Future<Directory> Function() _parent;

  Future<Directory> _folder() async =>
      Directory('${(await _parent()).path}${Platform.pathSeparator}books');

  @override
  Future<String> path(String name) async =>
      '${(await _folder()).path}${Platform.pathSeparator}$name';

  @override
  Future<Set<String>> names() async {
    final folder = await _folder();
    if (!folder.existsSync()) return const {};
    return {
      await for (final file in folder.list())
        if (file is File) file.uri.pathSegments.last,
    };
  }

  @override
  Future<void> write(String name, Uint8List bytes) async {
    await (await _folder()).create(recursive: true);
    // A file under its real name is always whole.
    final part = File('${await path(name)}.part');
    try {
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(await path(name));
    } catch (_) {
      if (part.existsSync()) await part.delete();
      rethrow;
    }
  }

  @override
  Future<Uint8List> read(String name) async =>
      File(await path(name)).readAsBytes();

  @override
  Future<void> delete(String name) async {
    final file = File(await path(name));
    if (file.existsSync()) await file.delete();
  }
}

/// For tests.
class FakeBookFiles implements BookFiles {
  final files = <String, Uint8List>{};
  Object? error;

  @override
  Future<Set<String>> names() async => files.keys.toSet();

  @override
  Future<void> write(String name, Uint8List bytes) async {
    if (error case final error?) throw error;
    files[name] = bytes;
  }

  @override
  Future<Uint8List> read(String name) async =>
      files[name] ?? (throw FileSystemException('Not there', name));

  @override
  Future<String> path(String name) async => name;

  @override
  Future<void> delete(String name) async => files.remove(name);
}
