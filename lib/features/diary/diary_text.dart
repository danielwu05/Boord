import '../../core/day.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';

/// What the five moods are called, from 1 to 5.
const moodNames = ['Very bad', 'Bad', 'Okay', 'Good', 'Very good'];

/// [text] with [more] on a line of its own at the end. What was there is not
/// touched, since someone may be typing in it.
String appendText(String text, String more) =>
    text.isEmpty || text.endsWith('\n') ? '$text$more' : '$text\n$more';

/// All of [texts], oldest first, as one. Lines that two of them share at the
/// beginning or the end come only once, and so does a text whose lines are all
/// in another one, in a row. Nothing else is left out.
String joinTexts(Iterable<String> texts) => texts.fold('', _join);

String _join(String a, String b) {
  if (b.trim().isEmpty || _covers(a, b)) return a;
  if (a.trim().isEmpty || _covers(b, a)) return b;
  final x = a.split('\n'), y = b.split('\n');
  final shorter = x.length < y.length ? x.length : y.length;
  var start = 0;
  while (start < shorter && x[start] == y[start]) {
    start++;
  }
  var end = 0;
  while (end < shorter - start &&
      x[x.length - 1 - end] == y[y.length - 1 - end]) {
    end++;
  }
  return [
    ...x.sublist(0, x.length - end),
    if (start == 0 && end == 0) '',
    ...y.sublist(start),
  ].join('\n');
}

/// Whether the lines of [b] are in [a]. Whole lines only: "Met Ann" is not in
/// "Met Anna at the park".
bool _covers(String a, String b) => '\n$a\n'.contains('\n$b\n');

final _space = RegExp(r'\s+');

/// The beginning of [text] on one line.
String previewOf(String text, {int length = 80}) {
  final line = text.trim().replaceAll(_space, ' ');
  final characters = line.runes;
  if (characters.length <= length) return line;
  return '${String.fromCharCodes(characters.take(length)).trimRight()}…';
}

int wordCount(String text) =>
    text.trim().isEmpty ? 0 : text.trim().split(_space).length;

String wordsText(String text) {
  final words = wordCount(text);
  return words == 1 ? '1 word' : '$words words';
}

/// `Saturday 26 December`, with the year when it is not [today]'s.
String entryTitle(Day day, DateOrder order, Day today) => day.year == today.year
    ? formatLongDay(day, order)
    : '${formatLongDay(day, order)} ${day.year}';

/// `Sat 26 Dec`, with the year when it is not [today]'s.
String entryDate(Day day, DateOrder order, Day today) => day.year == today.year
    ? formatShortDay(day, order)
    : '${formatShortDay(day, order)} ${day.year}';
