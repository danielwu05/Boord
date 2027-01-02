import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/platform/book_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('files are written, listed, read and deleted', () async {
    final folder = Directory.systemTemp.createTempSync('books');
    addTearDown(() => folder.deleteSync(recursive: true));
    final files = FolderBookFiles(() async => folder);
    expect(await files.names(), isEmpty);
    await files.write('a.pdf', Uint8List.fromList([1, 2]));
    await files.write('a.pdf', Uint8List.fromList([3]));
    expect(await files.names(), {'a.pdf'});
    expect(await files.read('a.pdf'), [3]);
    expect(File(await files.path('a.pdf')).existsSync(), isTrue);
    await files.delete('a.pdf');
    await files.delete('a.pdf');
    expect(await files.names(), isEmpty);
  });
}
