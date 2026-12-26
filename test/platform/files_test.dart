import 'dart:typed_data';

import 'package:borrd/platform/files.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

final class _File extends PlatformFile {
  _File(this.name, this.bytes);

  @override
  final String name;
  final Uint8List? bytes;

  @override
  Uri get uri => Uri.file('/tmp/$name');

  @override
  Future<Uint8List> readAsBytes() async => bytes ?? (throw StateError('gone'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  Uri? savedAt;
  Object? error;
  PlatformFile? picked;
  (String, Uint8List)? saved;
  (FileType, List<String>?)? asked;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error case final error?) throw error;
    saved = (fileName, bytes);
    return savedAt;
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error case final error?) throw error;
    asked = (type, allowedExtensions);
    return picked;
  }
}

void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  const files = PickerFiles();
  late _Picker picker;

  setUp(() => FilePickerPlatform.instance = picker = _Picker());

  test('save tells a saved file from a cancelled one', () async {
    picker.savedAt = Uri.parse('content://documents/1');
    expect(await files.save('a.borrd', bytes), isTrue);
    expect(picker.saved, ('a.borrd', bytes));
    picker.savedAt = null;
    expect(await files.save('a.borrd', bytes), isFalse);
  });

  test('a failed save is an error, never a cancel', () async {
    picker.error = StateError('disk full');
    await expectLater(
      files.save('a.borrd', bytes),
      throwsA(isA<FilesException>()),
    );
  });

  test('pick returns the name and bytes, or null when cancelled', () async {
    expect(await files.pick(['borrd']), isNull);
    expect(picker.asked?.$1, FileType.custom);
    expect(picker.asked?.$2, ['borrd']);
    picker.picked = _File('a.borrd', bytes);
    final picked = await files.pick(['borrd']);
    expect(picked?.name, 'a.borrd');
    expect(picked?.bytes, bytes);
  });

  test('no extensions means any file', () async {
    await files.pick([]);
    expect(picker.asked?.$1, FileType.any);
  });

  test('a file that cannot be read is an error', () async {
    picker.picked = _File('a.borrd', null);
    await expectLater(files.pick(['borrd']), throwsA(isA<FilesException>()));
  });

  test('the fake records saves and hands out the next pick', () async {
    final fake = FakeFiles();
    expect(await fake.save('a', bytes), isTrue);
    expect(fake.saved['a'], bytes);
    fake.cancels = true;
    expect(await fake.save('b', bytes), isFalse);
    expect(fake.saved.containsKey('b'), isFalse);
    fake.cancels = false;
    fake.nextPick = PickedFile('c', bytes);
    expect((await fake.pick([]))?.name, 'c');
  });
}
