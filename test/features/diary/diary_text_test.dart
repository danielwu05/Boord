import 'dart:math';

import 'package:borrd/features/diary/diary_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a note goes on a line of its own and changes nothing before it', () {
    expect(appendText('', 'b'), 'b');
    expect(appendText('a ', 'b'), 'a \nb');
    expect(appendText('a\n', 'b'), 'a\nb');
  });

  test('joining keeps every line and repeats no shared beginning or end', () {
    expect(joinTexts(['a', 'b']), 'a\n\nb');
    expect(
      joinTexts(['same\nold\nend', 'same\nnew\nend']),
      'same\nold\nnew\nend',
    );
    expect(joinTexts(['a', 'a\nmore']), 'a\nmore');
    expect(joinTexts(['a\nmore', 'a']), 'a\nmore');
    expect(joinTexts(['', 'b']), 'b');
    expect(joinTexts(['a', '  ']), 'a');
    expect(joinTexts(['x\n1', 'x\n2', 'x\n3']), 'x\n1\n2\n3');
    expect(joinTexts(['a\na', 'a\na\na']), 'a\na\na');
  });

  test('joining leaves out a text only when the other one has its lines', () {
    expect(joinTexts(['A party', 'art']), 'A party\n\nart');
    expect(joinTexts(['art', 'A party']), 'art\n\nA party');
    expect(joinTexts(['one\ntwo\nthree', 'two']), 'one\ntwo\nthree');
    expect(joinTexts(['two', 'one\ntwo\nthree']), 'one\ntwo\nthree');
    expect(
      joinTexts(['Met Anna at the park', 'Met Ann']),
      'Met Anna at the park\n\nMet Ann',
    );
  });

  test('joining random texts loses no line', () {
    final random = Random(9);
    const lines = ['a', 'an', 'a b', 'an a', '', ' ', 'b', 'ba'];
    String text() => [
      for (var i = random.nextInt(5); i >= 0; i--)
        lines[random.nextInt(lines.length)],
    ].join('\n');
    int count(String text, String line) =>
        text.split('\n').where((l) => l == line).length;
    for (var i = 0; i < 20000; i++) {
      final a = text(), b = text();
      final joined = joinTexts([a, b]);
      for (final line in lines.where((line) => line.trim().isNotEmpty)) {
        expect(
          count(joined, line),
          greaterThanOrEqualTo(max(count(a, line), count(b, line))),
          reason: '"$a" and "$b" gave "$joined"',
        );
      }
    }
  });

  test('previews are one line and do not split characters', () {
    expect(previewOf(' a\n\n b '), 'a b');
    expect(previewOf('😀' * 5, length: 3), '😀😀😀…');
    expect(wordsText('one'), '1 word');
    expect(wordsText(' one  two\n'), '2 words');
  });
}
