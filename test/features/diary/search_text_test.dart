import 'dart:math';

import 'package:borrd/features/diary/search_text.dart';
import 'package:borrd/shell/text_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds exactly what textMatches finds', () {
    final random = Random(3);
    const letters = 'aAbeEéÉãÃçÇñöÖßøłŁžŽ 日😀ıſ';
    String text(int length) => String.fromCharCodes([
      for (var i = 0; i < length; i++)
        letters.codeUnitAt(random.nextInt(letters.length)),
    ]);
    var found = 0;
    for (var i = 0; i < 20000; i++) {
      final long = text(12), query = text(1 + random.nextInt(2));
      final expected = textMatches(long, query);
      if (expected) found++;
      expect(SearchText(long).matches(query), expected, reason: '$long $query');
    }
    expect(found, inInclusiveRange(2000, 18000));
    expect(SearchText('São Paulo').matches(''), isTrue);
  });
}
