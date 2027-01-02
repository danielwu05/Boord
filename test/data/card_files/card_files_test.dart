import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/data/card_files/anki_write.dart';
import 'package:borrd/data/card_files/card_file.dart';
import 'package:borrd/data/card_files/card_texts.dart';
import 'package:borrd/data/card_files/html_text.dart';
import 'package:flutter_test/flutter_test.dart';

List<FileCard> _read(String text, [String name = 'cards.csv']) =>
    readCardFile(name, utf8.encode(text));

typedef _Parts = (String, String, String, String);

List<_Parts> _parts(List<FileCard> cards) => [
  for (final c in cards) (c.topic, c.front, c.back, c.tags.join('|')),
];

const _cards = [
  FileCard(
    topic: 'Biology / Cells',
    front: 'What does "it" do, exactly?',
    back: 'Line one\nLine two; and, more',
    tags: ['exam', 'chapter 2'],
  ),
  FileCard(front: '1 < 2 & 3', back: '# not a topic\nQ: nor a card'),
  FileCard(topic: 'Français', front: 'été 漢字', back: 'summer'),
];

void main() {
  for (final name in ['old.apkg', 'new.apkg', 'new.colpkg']) {
    test('reads $name, made by Anki itself', () {
      final cards = readCardFile(
        name,
        File('test/data/card_files/anki/$name').readAsBytesSync(),
      );
      expect(cards, hasLength(26));
      expect(cards.every((c) => c.topic == 'Biology / Cells'), isTrue);
      FileCard of(String front) => cards.singleWhere((c) => c.front == front);
      final first = of('What does a mitochondrion do?');
      expect(first.back, 'Makes ATP\nfor the cell & more');
      expect(first.tags, unorderedEquals(['exam', 'chapter::2']));
      expect(first.reviews.single.grade, 3);
      expect(of('der Zellkern').back, 'nucleus');
      expect(of('nucleus').back, 'der Zellkern');
      expect(of('Water is [formula] and salt is NaCl').back, contains('H2O'));
      expect(of('Water is H2O and salt is […]').back, endsWith('Chemistry'));
      expect(of('Picture (picture)').back, '(sound) yes');
      expect(of('Frage 7 äöü 漢字').back, startsWith('Antwort 7 lorem'));
    });
  }

  test('an Anki package comes back the same', () {
    final bytes = writeAnki(_cards, ['a', 'b', 'c'], DateTime(2026, 5, 1));
    // For a look at it with Anki itself.
    if (Platform.environment['ANKI_OUT'] case final path?) {
      File(path).writeAsBytesSync(bytes);
    }
    expect(_parts(readCardFile('x.apkg', bytes)), [
      (_cards[0].topic, _cards[0].front, _cards[0].back, 'exam|chapter 2'),
      ('borrd', _cards[1].front, _cards[1].back, ''),
      (_cards[2].topic, _cards[2].front, _cards[2].back, ''),
    ]);
  });

  test('CSV, JSON and Markdown come back the same', () {
    for (final (name, text) in [
      ('x.csv', writeCardTable(_cards)),
      ('x.tsv', writeCardTable(_cards, separator: '\t')),
      ('x.json', writeCardJson(_cards)),
      ('x.md', writeCardMarkdown(_cards)),
    ]) {
      expect(
        _parts(_read(text, name)),
        unorderedEquals(_parts(_cards)),
        reason: '$name\n$text',
      );
    }
  });

  test('the separator is found, and titles are not cards', () {
    for (final separator in [',', ';', '\t', '|']) {
      final text = ['Question', 'Answer'].join(separator);
      expect(_parts(_read('$text\na${separator}b\nc${separator}d')), [
        ('', 'a', 'b', ''),
        ('', 'c', 'd', ''),
      ]);
    }
    expect(_parts(_read('a, b\tc\nd, e, f\tg', 'quizlet.txt')), [
      ('', 'a, b', 'c', ''),
      ('', 'd, e, f', 'g', ''),
    ]);
  });

  test('a text export of Anki says what its columns are', () {
    const text =
        '#separator:tab\n#html:true\n#deck column:1\n#tags column:4\n'
        'Bio::Cells\tWhat?\t"<b>This</b><br>&amp; that"\texam hard\n';
    expect(_parts(_read(text, 'x.txt')), [
      ('Bio / Cells', 'What?', 'This\n& that', 'exam|hard'),
    ]);
  });

  test('old and odd encodings are read', () {
    expect(
      readCardFile('x.csv', latin1.encode('été,summer')).single.front,
      'été',
    );
    final utf16 = Uint8List.fromList([
      0xff, 0xfe, //
      for (final unit in 'ä\tb'.codeUnits) ...[unit & 0xff, unit >> 8],
    ]);
    expect(readCardFile('x.txt', utf16).single.front, 'ä');
    expect(readCardFile('x', utf8.encode('\ufeffa,b')).single.front, 'a');
  });

  test('a file without cards, or a damaged one, says so', () {
    for (final (name, bytes) in <(String, List<int>)>[
      ('x.csv', []),
      ('x.csv', utf8.encode('\n\n')),
      ('x.json', utf8.encode('{"cards": ')),
      ('x.json', utf8.encode('{"a": 1}')),
      ('x.apkg', [0x50, 0x4b, 3, 4, 9, 9, 9]),
      ('x.png', [0x89, 0x50, 0, 0, 0, 1]),
    ]) {
      expect(
        () => readCardFile(name, Uint8List.fromList(bytes)),
        throwsA(isA<CardFileException>()),
        reason: '$name $bytes',
      );
    }
  });

  test('HTML becomes text', () {
    expect(textOfHtml('a<br/>b<div>c</div><div>d</div>'), 'a\nb\nc\n\nd');
    expect(
      textOfHtml('1 &lt; 2 &#228; &#x41; &unknown;'),
      '1 < 2 ä A &unknown;',
    );
    expect(textOfHtml('<ul><li>x</li><li>y</li></ul>'), '- x\n- y');
    expect(textOfHtml('no markup, a < b'), 'no markup, a < b');
    expect(textOfHtml(htmlOfText('a < b\n& c')), 'a < b\n& c');
  });
}
