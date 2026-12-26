import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/data/zip.dart';
import 'package:flutter_test/flutter_test.dart';

/// Other programs have to agree that the zip files are right.
void main() {
  final files = {
    'Tasks.md': '- [ ] Read\n',
    'Diary/2026-12-26.md': 'Olá\r\n\u0000 # *x* 😀\n' * 5000,
    'Topics/Café 日本 😀.md': 'é',
    'Topics/e\u0301.md': '',
    '${'Long name ' * 10}.md': 'x',
  };
  final time = DateTime(2026, 12, 26, 13, 45, 58);
  late Directory folder;
  late File zip;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('borrd');
    addTearDown(() => folder.deleteSync(recursive: true));
    zip = File('${folder.path}/export.zip');
  });

  test('Python reads the same names, texts and dates', () {
    zip.writeAsBytesSync(zipTexts(files, time));
    final run = Process.runSync('python3', [
      '-I',
      '-c',
      'import base64, json, sys, zipfile\n'
          'z = zipfile.ZipFile(sys.argv[1])\n'
          'assert z.testzip() is None\n'
          'print(json.dumps([[i.filename, list(i.date_time), i.flag_bits, '
          'oct(i.external_attr >> 16), '
          'base64.b64encode(z.read(i)).decode()] for i in z.infolist()]))',
      zip.path,
    ]);
    expect(run.stderr, isEmpty);
    expect(jsonDecode(run.stdout as String), [
      for (final MapEntry(:key, :value) in files.entries)
        [
          key,
          [2026, 12, 26, 13, 45, 58],
          1 << 11,
          '0o100644',
          base64Encode(utf8.encode(value)),
        ],
    ]);
  }, skip: _missing('python3'));

  test('unzip finds no faults and unpacks every file', () {
    zip.writeAsBytesSync(zipTexts(files, time));
    final check = Process.runSync('unzip', ['-tq', zip.path]);
    expect(check.exitCode, 0, reason: '${check.stdout}${check.stderr}');
    final out = '${folder.path}/out';
    final run = Process.runSync(
      'unzip',
      ['-q', zip.path, '-d', out],
      environment: {'LC_ALL': 'C.UTF-8'},
    );
    expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    files.forEach((path, text) {
      expect(File('$out/$path').readAsBytesSync(), utf8.encode(text));
    });
  }, skip: _missing('unzip'));

  test('an empty zip is valid', () {
    zip.writeAsBytesSync(zipTexts({}, time));
    final run = Process.runSync('python3', ['-m', 'zipfile', '-t', zip.path]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
  }, skip: _missing('python3'));

  test('dates outside what a zip can hold are moved into it', () {
    for (final year in [1970, 2200]) {
      expect(zipTexts({'a': 'b'}, DateTime(year)), isA<Uint8List>());
    }
  });

  test('more files than a zip can hold are refused', () {
    final many = {for (var i = 0; i < 65536; i++) '$i': ''};
    expect(() => zipTexts(many, time), throwsArgumentError);
  });
}

String? _missing(String program) =>
    Process.runSync('which', [program]).exitCode == 0
    ? null
    : '$program is not installed';
