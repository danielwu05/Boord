import 'dart:typed_data';

import 'package:borrd/features/reader/epub.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  List<EpubBlock> blocks(String body) =>
      parseEpub(epubOf([body])).parts.single.blocks;

  String refused(Uint8List bytes) {
    try {
      parseEpub(bytes);
    } on BookException catch (error) {
      return error.message;
    }
    return fail('It was read');
  }

  test('title, writer and the order of the parts', () {
    final book = parseEpub(epubOf(['<p>One</p>', '<p/>', '<p>Two</p>']));
    expect(book.title, 'The Lamp');
    expect(book.author, 'Ada Grey');
    expect([for (final part in book.parts) part.text], ['One\n', 'Two\n']);
  });

  test('blocks and their looks', () {
    final found = blocks(
      '<h1 id="a">A  <i>big</i>\n day</h1><p>It was <b>very</b> late.</p>'
      '<blockquote><p>So</p></blockquote>'
      '<ul><li>One<ul><li>Two</li></ul></li></ul>'
      '<pre>a\n  b</pre><hr/><img src="../i/x.png" alt="A lamp"/>',
    );
    expect(
      [for (final b in found) (b.kind, b.text, b.level)],
      [
        (EpubKind.heading, 'A big day', 1),
        (EpubKind.text, 'It was very late.', 0),
        (EpubKind.quote, 'So', 0),
        (EpubKind.item, 'One', 1),
        (EpubKind.item, 'Two', 2),
        (EpubKind.code, 'a\n  b', 0),
        (EpubKind.rule, '', 0),
        (EpubKind.image, 'A lamp', 0),
      ],
    );
    expect(found.last.image, 'OEBPS/i/x.png');
    final bold = found[1].runs.single;
    expect(found[1].text.substring(bold.start, bold.end), 'very');
    expect(bold.bold && !bold.italic, isTrue);
  });

  test('text outside paragraphs, closed tags, line breaks and entities', () {
    final found = blocks(
      'Loose<p><a id="x"/>After <span/>it &amp; more&nbsp;&hellip;</p>'
      '<div>One<br/>two<p>three</p>four</div>',
    );
    expect(
      [for (final b in found) b.text],
      ['Loose', 'After it & more\u00a0…', 'One\ntwo', 'three', 'four'],
    );
  });

  test('scripts, and how to say a character, are left out', () {
    expect(
      blocks(
        '<p><ruby>漢<rp>(</rp><rt>kan</rt><rp>)</rp></ruby>字</p>'
        '<script>x()</script><style>p{}</style>',
      ).single.text,
      '漢字',
    );
  });

  test('contents from the nav, with places inside a part', () {
    final book = parseEpub(
      epubOf(
        ['<h1>A</h1>', '<h1>B</h1><p>x</p><h2 id="late">C</h2>'],
        nav:
            '<html><body><nav epub:type="landmarks"><ol><li><a href="text/c%200.xhtml">Cover</a></li></ol></nav>'
            '<nav epub:type="toc"><ol><li><a href="text/c%200.xhtml">First</a></li>'
            '<li><a href="text/c%201.xhtml">Second</a><ol><li>'
            '<a href="text/c%201.xhtml#late">Later</a></li></ol></li>'
            '<li><a href="gone.xhtml">Gone</a></li></ol></nav></body></html>',
      ),
    );
    expect(
      [for (final e in book.contents) (e.title, e.part, e.at, e.depth)],
      [('First', 0, 0, 0), ('Second', 1, 0, 0), ('Later', 1, 4, 1)],
    );
    expect(book.parts[1].text.substring(4), 'C\n');
    expect(book.nameOf(0), 'First');
  });

  test('contents from the ncx, or else from headings', () {
    final old = parseEpub(
      epubOf(
        ['<p>x</p>', '<p>y</p>'],
        ncx:
            '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>'
            '<navPoint><navLabel><text>Part one</text></navLabel>'
            '<content src="text/c%200.xhtml"/><navPoint><navLabel>'
            '<text>Chapter</text></navLabel><content src="text/c%201.xhtml"/>'
            '</navPoint></navPoint></navMap></ncx>',
      ),
    );
    expect(
      [for (final e in old.contents) (e.title, e.part, e.depth)],
      [('Part one', 0, 0), ('Chapter', 1, 1)],
    );
    final plain = parseEpub(epubOf(['<h1>A</h1><h2>B</h2><h3>C</h3>']));
    expect([for (final e in plain.contents) e.title], ['A', 'B']);
  });

  test('places in a part, and how much is before them', () {
    final book = parseEpub(epubOf(['<p>abc</p><p>def</p>', '<p>ghijklm</p>']));
    final part = book.parts.first;
    expect(part.starts, [0, 4]);
    expect(
      [
        for (final at in [0, 3, 4, 7, 99]) part.blockAt(at),
      ],
      [0, 0, 1, 1, 1],
    );
    expect(book.share(0, 0), 0);
    expect(book.share(1, 0), 0.5);
    expect(book.share(1, 8), 1);
  });

  test('a picture is read, and a missing one is null', () {
    final bytes = epubOf(
      ['<p>x</p>'],
      more: {
        'OEBPS/i/x.png': [1, 2, 3],
      },
    );
    expect(epubImage((bytes, 'OEBPS/i/x.png')), [1, 2, 3]);
    expect(epubImage((bytes, 'OEBPS/i/y.png')), isNull);
  });

  test('what cannot be read says why', () {
    expect(refused(Uint8List.fromList([1, 2, 3])), contains('EPUB'));
    expect(refused(zipOf({'a.txt': 'x'})), contains('not an EPUB'));
    expect(refused(epubOf(['<p/>'])), contains('no text'));
    String lock(String path) =>
        '<encryption><CipherReference URI="$path"/></encryption>';
    expect(
      refused(
        epubOf(
          ['<p>x</p>'],
          more: {'META-INF/encryption.xml': lock('OEBPS/text/c 0.xhtml')},
        ),
      ),
      contains('copy protected'),
    );
    // Scrambled fonts are no reason to refuse.
    final fonts = epubOf(
      ['<p>x</p>'],
      more: {'META-INF/encryption.xml': lock('OEBPS/f.otf')},
    );
    expect(parseEpub(fonts).parts, hasLength(1));
  });

  test('a file cut short is refused and does not crash', () {
    final whole = epubOf(['<p>${'word ' * 400}</p>']);
    for (var cut = 0; cut < whole.length; cut += 97) {
      try {
        parseEpub(Uint8List.sublistView(whole, 0, cut));
      } on BookException {
        // Right.
      }
    }
  });
}
