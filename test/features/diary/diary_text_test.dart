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

  test('previews are one line and do not split characters', () {
    expect(previewOf(' a\n\n b '), 'a b');
    expect(previewOf('😀' * 5, length: 3), '😀😀😀…');
    expect(wordsText('one'), '1 word');
    expect(wordsText(' one  two\n'), '2 words');
  });
}
