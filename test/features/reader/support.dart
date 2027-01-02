import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

Uint8List zipOf(Map<String, Object> files) {
  final zip = Archive();
  files.forEach(
    (path, content) => zip.addFile(
      ArchiveFile.bytes(
        path,
        content is String ? utf8.encode(content) : content as List<int>,
      ),
    ),
  );
  return ZipEncoder().encodeBytes(zip);
}

/// An EPUB with a file for each of [chapters], and [more] files.
Uint8List epubOf(
  List<String> chapters, {
  String title = 'The Lamp',
  String? nav,
  String? ncx,
  Map<String, Object> more = const {},
}) => zipOf({
  'mimetype': 'application/epub+zip',
  'META-INF/container.xml':
      '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
      '<rootfiles><rootfile full-path="OEBPS/book.opf"/></rootfiles>'
      '</container>',
  'OEBPS/book.opf':
      '<package xmlns="http://www.idpf.org/2007/opf" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata>'
      '<dc:title>$title</dc:title><dc:creator>Ada Grey</dc:creator>'
      '</metadata><manifest>'
      '${[for (final i in chapters.indexed) '<item id="c${i.$1}" href="text/c%20${i.$1}.xhtml"/>'].join()}'
      '${nav == null ? '' : '<item id="nav" href="nav.xhtml" properties="nav"/>'}'
      '${ncx == null ? '' : '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>'}'
      '</manifest><spine>'
      '${[for (final i in chapters.indexed) '<itemref idref="c${i.$1}"/>'].join()}'
      '</spine></package>',
  for (final (i, text) in chapters.indexed)
    'OEBPS/text/c $i.xhtml':
        '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml">'
        '<head><title/></head><body>$text</body></html>',
  'OEBPS/nav.xhtml': ?nav,
  'OEBPS/toc.ncx': ?ncx,
  ...more,
});
