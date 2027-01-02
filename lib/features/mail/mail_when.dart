import '../../core/day.dart';
import '../../data/settings.dart' show DateOrder;
import '../../shell/capture_parser.dart';

/// What an email seems to be about: a day, and maybe a time and a length.
typedef MailWhen = ({Day day, DateTime? start, int? minutes});

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

const _month =
    '(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    'aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';

final _iso = RegExp(r'(?<!\d)(\d{4})-(\d\d)-(\d\d)(?!\d)');
final _dayFirst = RegExp(
  '(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?(?: of)? $_month\\b\\.?,?(?: (\\d{4}))?',
  caseSensitive: false,
);
final _monthFirst = RegExp(
  '\\b$_month\\.? (\\d{1,2})(?:st|nd|rd|th)?(?![\\d:])(?:,? (\\d{4}))?',
  caseSensitive: false,
);
final _numbers = RegExp(
  r'(?<![\d./-])(\d{1,2})[./](\d{1,2})[./](\d{4}|\d\d)(?![\d/])',
);

/// The first day that [subject] or [text] names, and the time next to it.
/// Words such as "tomorrow" count from [sent].
MailWhen? findWhen(
  String subject,
  String text, {
  required DateTime sent,
  required DateOrder order,
}) {
  final lines = [
    subject,
    // What is quoted from an earlier email is about something else.
    for (final line in text.split('\n').take(400))
      if (line.trim().isNotEmpty && !line.trimLeft().startsWith('>'))
        line.length > 2000 ? line.substring(0, 2000) : line,
  ];
  CaptureGuess read(String line) => parseCapture(
    line.replaceAll('::', ' '),
    chosen: CaptureType.event,
    now: sent,
  );
  for (final (i, line) in lines.indexed) {
    Day? day;
    var rest = line;
    if (_written(line, Day.of(sent.toLocal()), order) case (
      final found,
      final start,
      final end,
    )) {
      day = found;
      rest = '${line.substring(0, start)} ${line.substring(end)}';
    } else {
      final guess = read(line);
      // A time alone is mostly that of something else.
      if (guess.due == null || _hasNoDay(line)) continue;
      return (day: guess.due!, start: guess.start, minutes: guess.minutes);
    }
    // The time is often on a line of its own.
    for (final near in [rest, ...lines.skip(i + 1).take(3)]) {
      final guess = read(near);
      if (guess.start case final time?) {
        return (
          day: day,
          start: day.at(time.hour, time.minute),
          minutes: guess.minutes,
        );
      }
    }
    return (day: day, start: null, minutes: null);
  }
  return null;
}

final _dayWords = RegExp(
  r'\b(today|tonight|tomorrow|monday|tuesday|wednesday|thursday|friday|'
  r'saturday|sunday)\b',
  caseSensitive: false,
);

bool _hasNoDay(String line) => !_dayWords.hasMatch(line);

(Day, int, int)? _written(String line, Day sent, DateOrder order) {
  (Day, int, int)? best;
  void add(Match m, int? year, int month, int date) {
    if (best != null && best!.$2 <= m.start) return;
    var full = year ?? sent.year;
    if (full < 100) full += 2000;
    if (full < 1900 || full > 2200 || month < 1 || month > 12 || date < 1) {
      return;
    }
    if (date > DateTime.utc(full, month + 1, 0).day) return;
    var day = Day(full, month, date);
    // "3 January" in an email from December is in the next year.
    if (year == null && sent.diff(day) > 60) {
      if (date > DateTime.utc(full + 1, month + 1, 0).day) return;
      day = Day(full + 1, month, date);
    }
    best = (day, m.start, m.end);
  }

  int month(String name) =>
      _months.indexOf(name.toLowerCase().substring(0, 3)) + 1;
  for (final m in _iso.allMatches(line)) {
    add(m, int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  for (final m in _dayFirst.allMatches(line)) {
    add(
      m,
      m[3] == null ? null : int.parse(m[3]!),
      month(m[2]!),
      int.parse(m[1]!),
    );
  }
  for (final m in _monthFirst.allMatches(line)) {
    add(
      m,
      m[3] == null ? null : int.parse(m[3]!),
      month(m[1]!),
      int.parse(m[2]!),
    );
  }
  for (final m in _numbers.allMatches(line)) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!), year = int.parse(m[3]!);
    final monthFirst = (order == DateOrder.mdy && a <= 12) || b > 12;
    add(m, year, monthFirst ? a : b, monthFirst ? b : a);
  }
  return best;
}
