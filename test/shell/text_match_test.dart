import 'package:borrd/shell/text_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ignores case and accents on both sides', () {
    expect(textMatches('Álgebra Linear', 'algebra'), isTrue);
    expect(textMatches('Revisao', 'revisão'), isTrue);
    expect(textMatches('Physics', 'chem'), isFalse);
    expect(textMatches('anything', ''), isTrue);
  });

  test('gives the place in the original text', () {
    expect(findMatch('São Paulo', 'pau'), (start: 4, end: 7));
    // Lowered, this letter is two code units long.
    expect(findMatch('İİ abc', 'abc'), (start: 3, end: 6));
    expect(findMatch('abc', ''), isNull);
    expect(findMatch('😀 Ação', 'acao'), (start: 3, end: 7));
    expect(findMatch('İ Ação', 'AÇÃO'), (start: 2, end: 6));
    expect(findMatch('Ünïcödé', 'code'), (start: 3, end: 7));
  });

  test('knows every accented letter, in both cases', () {
    const accented = 'àáâãäåāăąçćčďèéêëēęěìíîïīłñńňòóôõöøōőŕřśšťùúûüūůűýÿźžż';
    const plain = 'aaaaaaaaacccdeeeeeeeiiiiilnnnoooooooorrsstuuuuuuuyyzzz';
    expect(findMatch(accented, plain), (start: 0, end: plain.length));
    expect(textMatches(accented.toUpperCase(), plain), isTrue);
    expect(textMatches(plain, accented.toUpperCase()), isTrue);
  });
}
