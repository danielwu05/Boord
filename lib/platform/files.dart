import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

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
  Future<PickedFile?> pick(List<String> extensions);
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
  Future<PickedFile?> pick(List<String> extensions) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Open file',
        type: extensions.isEmpty ? FileType.any : FileType.custom,
        allowedExtensions: extensions.isEmpty ? null : extensions,
      );
      if (file == null) return null;
      return PickedFile(file.name, await file.readAsBytes());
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
  Future<PickedFile?> pick(List<String> extensions) async =>
      cancels ? null : nextPick;
}
