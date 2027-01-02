import 'package:borrd/data/models.dart';
import 'package:borrd/features/reader/books.dart';
import 'package:borrd/features/reader/speed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('words keep their places and pauses', () {
    final words = speedWords('One, two.\n"Three?" four');
    expect(
      [for (final w in words) (w.text, w.at, w.pause)],
      [
        ('One,', 0, SpeedPause.comma),
        ('two.', 5, SpeedPause.stop),
        ('"Three?"', 10, SpeedPause.stop),
        ('four', 19, SpeedPause.none),
      ],
    );
    expect(speedWords(' \n '), isEmpty);
  });

  test('long words come in pieces that hold all their letters', () {
    for (final word in [
      'thermodynamics', 'internationalisation', 'Donaudampfschifffahrt', //
      'strengthlessness',
      'électromagnétique',
      'термодинамика',
      'rhythmhymnlynx',
      '漢字' * 8, '\u{20000}' * 12,
    ]) {
      final pieces = speedWords('$word,');
      expect(pieces.length, greaterThan(1), reason: word);
      expect(
        [
          for (final (i, p) in pieces.indexed)
            i < pieces.length - 1
                ? p.text.substring(0, p.text.length - 1)
                : p.text,
        ].join(),
        '$word,',
      );
      expect({for (final p in pieces) p.at}, {0});
      expect(pieces.last.pause, SpeedPause.comma);
      expect(pieces.first.pause, SpeedPause.none);
    }
    expect(speedWords('thermodynamics', split: 16), hasLength(1));
    expect(speedWords('thermodynamics', split: 14), hasLength(1));
  });

  test('sentences', () {
    final words = speedWords('A b. C d e. F g');
    int go(int from, {required bool next}) =>
        speedSentence(words, from, next: next);
    expect(
      [go(0, next: true), go(2, next: true), go(5, next: true)],
      [2, 5, 6],
    );
    expect(
      [go(6, next: false), go(5, next: false), go(1, next: false)],
      [5, 2, 0],
    );
    expect(speedSentence(const [], 0, next: true), 0);
  });

  test('time and settings', () {
    const settings = SpeedSettings(wpm: 300);
    SpeedWord word(SpeedPause pause) => SpeedWord('x', 0, pause);
    expect(settings.timeFor(word(SpeedPause.none)).inMilliseconds, 200);
    expect(settings.timeFor(word(SpeedPause.comma)).inMilliseconds, 300);
    expect(settings.timeFor(word(SpeedPause.stop)).inMilliseconds, 500);
    final read = SpeedSettings.fromJson(const {'wpm': 9000, 'comma': 'x'});
    expect((read.wpm, read.comma), (1000, 1.5));
    expect(SpeedSettings.fromJson('x').split, 9);
    expect(
      SpeedSettings.fromJson(settings.copyWith(split: 12).toJson()).split,
      12,
    );
  });

  test('a mark is found again when its text has moved', () {
    Highlight mark(int at, String text) =>
        Highlight(id: 'h', bookId: 'b', place: TextPlace(0, at), text: text);
    expect(findMark('a cat, a cat', mark(9, 'cat')), (9, 12));
    expect(findMark('xx a cat, a cat', mark(9, 'cat')), (12, 15));
    expect(findMark('a dog', mark(2, 'cat')), isNull);
    expect(findMark('a', mark(50, '')), isNull);
  });
}
