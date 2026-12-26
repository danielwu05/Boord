import 'dart:convert';
import 'dart:typed_data';

/// Packs [files], text by path, into a zip file without compressing them. Paths
/// use `/`. [time] is what the files are dated, in local time.
///
/// Throws an [ArgumentError] when there is more than a plain zip file can hold:
/// 65,535 files or 4 GB.
Uint8List zipTexts(Map<String, String> files, DateTime time) {
  const signatures = (file: 0x04034b50, entry: 0x02014b50, end: 0x06054b50);
  const version = 20;
  const utf8Names = 1 << 11;
  const madeOnUnix = 3 << 8;
  const readableFile = 0x81a4 << 16; // An ordinary file, rw-r--r--.
  if (files.length > 0xffff) {
    throw ArgumentError.value(files.length, 'files', 'Too many for a zip');
  }

  final local = time.toLocal();
  final year = local.year.clamp(1980, 2107);
  final date = (year - 1980) << 9 | local.month << 5 | local.day;
  final clock = local.hour << 11 | local.minute << 5 | local.second ~/ 2;

  final out = BytesBuilder(copy: false);
  final directory = BytesBuilder(copy: false);
  files.forEach((path, text) {
    final name = utf8.encode(path);
    final content = utf8.encode(text);
    final start = out.length;
    if (name.length > 0xffff || start + content.length > 0xfffffffe) {
      throw ArgumentError.value(path, 'files', 'Too long for a zip');
    }
    // The part that both headers share.
    final facts = _Fields()
      ..u16(version)
      ..u16(utf8Names)
      ..u16(0) // Stored, not compressed.
      ..u16(clock)
      ..u16(date)
      ..u32(_crc32(content))
      ..u32(content.length)
      ..u32(content.length)
      ..u16(name.length)
      ..u16(0); // No extra field.
    out
      ..add((_Fields()..u32(signatures.file)).bytes)
      ..add(facts.bytes)
      ..add(name)
      ..add(content);
    directory
      ..add(
        (_Fields()
              ..u32(signatures.entry)
              ..u16(madeOnUnix | version))
            .bytes,
      )
      ..add(facts.bytes)
      ..add(
        (_Fields()
              ..u16(0) // No comment.
              ..u16(0) // On the first disk.
              ..u16(0) // No internal attributes.
              ..u32(readableFile)
              ..u32(start))
            .bytes,
      )
      ..add(name);
  });

  final start = out.length;
  final entries = directory.takeBytes();
  if (start + entries.length > 0xfffffffe) {
    throw ArgumentError.value(files.length, 'files', 'Too long for a zip');
  }
  out
    ..add(entries)
    ..add(
      (_Fields()
            ..u32(signatures.end)
            ..u16(0)
            ..u16(0)
            ..u16(files.length)
            ..u16(files.length)
            ..u32(entries.length)
            ..u32(start)
            ..u16(0)) // No comment.
          .bytes,
    );
  return out.takeBytes();
}

/// Little-endian numbers, one after another.
class _Fields {
  final bytes = <int>[];

  void u16(int value) => bytes
    ..add(value & 0xff)
    ..add(value >> 8 & 0xff);

  void u32(int value) {
    u16(value);
    u16(value >> 16);
  }
}

final _crcTable = Uint32List.fromList([
  for (var i = 0; i < 256; i++)
    Iterable<int>.generate(
      8,
    ).fold(i, (value, _) => value.isOdd ? value >> 1 ^ 0xedb88320 : value >> 1),
]);

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc = crc >> 8 ^ _crcTable[(crc ^ byte) & 0xff];
  }
  return crc ^ 0xffffffff;
}
