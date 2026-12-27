import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

class PickedFile {
  const PickedFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

class FilesException implements Exception {
  const FilesException(this.message, [this.cause]);

  /// A sentence that can be shown to the user.
  final String message;
  final Object? cause;

  @override
  String toString() => 'FilesException: $message ($cause)';
}

/// The system's own save and open dialogs.
abstract class Files {
  /// Asks where to save [bytes], suggesting [name]. True once the file is
  /// written, false when the user cancelled. Throws a [FilesException] when
  /// it could not be saved.
  Future<bool> save(String name, Uint8List bytes);

  /// Asks for one file, or returns null when the user cancelled. Throws a
  /// [FilesException] when it could not be read.
  ///
  /// [extensions] have no dot, and an empty list allows any file. They only
  /// filter the dialog: Android shows every file for an extension it does not
  /// know, so check the content too.
  ///
  /// When the file does not begin with [start], only its first bytes are read.
  /// They are enough to see that it is another kind, and a film picked by
  /// mistake does not fill the memory.
  Future<PickedFile?> pick(
    List<String> extensions, {
    List<int> start = const [],
  });
}

class PickerFiles implements Files {
  const PickerFiles();

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    try {
      // On every platform the plugin also writes the bytes. On Linux a portal
      // that fails after opening looks the same as a cancel.
      return await FilePicker.saveFile(
            fileName: name,
            bytes: bytes,
            dialogTitle: 'Save file',
          ) !=
          null;
    } catch (error) {
      throw FilesException('The file could not be saved.', error);
    }
  }

  @override
  Future<PickedFile?> pick(
    List<String> extensions, {
    List<int> start = const [],
  }) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Open file',
        type: extensions.isEmpty ? FileType.any : FileType.custom,
        allowedExtensions: extensions.isEmpty ? null : extensions,
      );
      if (file == null) return null;
      final bytes = BytesBuilder(copy: false);
      var checked = 0;
      // Parts, because every platform can give those without reading it all.
      read:
      await for (final part in file.readAsByteStream()) {
        bytes.add(part);
        for (final byte in part) {
          if (checked == start.length) break;
          if (byte != start[checked++]) break read;
        }
      }
      return PickedFile(file.name, bytes.takeBytes());
    } catch (error) {
      throw FilesException('The file could not be opened.', error);
    }
  }
}

/// Records saves and hands out [nextPick] in tests.
class FakeFiles implements Files {
  final saved = <String, Uint8List>{};
  bool cancels = false;
  PickedFile? nextPick;

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    if (!cancels) saved[name] = bytes;
    return !cancels;
  }

  @override
  Future<PickedFile?> pick(
    List<String> extensions, {
    List<int> start = const [],
  }) async => cancels ? null : nextPick;
}
