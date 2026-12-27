import '../core/day.dart';

enum CaptureType { task, note, card, event, diary, session }

/// What quick capture understood from a line of text.
class CaptureGuess {
  const CaptureGuess({
    required this.type,
    required this.title,
    this.front,
    this.back,
    this.start,
    this.due,
    this.minutes,
    this.hint = '',
  });

  final CaptureType type;

  /// The text without the words that were understood.
  final String title;

  /// Both set for `front :: back`, otherwise both null.
  final String? front;
  final String? back;

  /// The local date and time; only set when a time was written.
  final DateTime? start;

  /// The day of an event, or the day a task is due.
  final Day? due;

  final int? minutes;

  /// One sentence on what will happen, or empty.
  final String hint;
}

// Unicode-aware word edges: `\b` would split words at accented letters.
const _word = r'[\p{L}\p{M}\p{N}_]';

const _weekdays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

final _dayWord = RegExp(
  '(?<!$_word|$_word-)'
  '(?:today|tonight|tomorrow|${_weekdays.join('|')})'
  '(?!$_word|[\'’-]$_word)',
  caseSensitive: false,
  unicode: true,
);

// Nothing word-like, no colon and no decimal point right before a number.
const _numberStart = '(?<!$_word|:|\\d[.,])';

const _meridiem = r'(?:am|pm|a\.m\.|p\.m\.)';

/// `3 pm`, `3:30pm` (groups 1 to 3) or `15:00`, `15h30` (groups 4 and 5).
/// `1h30` to `4h30` are left to [_duration].
final _time = RegExp(
  '$_numberStart'
  '(?:(1[0-2]|0?[1-9])(?:[:h]([0-5]\\d))? ?($_meridiem)'
  '|(?![1-4]h)([01]?\\d|2[0-3])[:h]([0-5]\\d)h?)'
  '(?!$_word|:\\d)',
  caseSensitive: false,
  unicode: true,
);

/// What may stand between the two ends of a range of times.
final _rangeJoin = RegExp(r'^(?:\s*[-–]\s*|\s+to\s+)$', caseSensitive: false);

/// A first end written as a bare hour, as in `3-4 pm`.
final _bareHour = RegExp(
  '$_numberStart(1[0-2]|0?[1-9])(?:\\s?[-–]\\s?|\\s+to\\s+)\$',
  caseSensitive: false,
  unicode: true,
);

const _hourUnit = '(?:hours?|h)';
const _minuteUnit = 'min(?:s|utes?)?';

/// Group 1 is the lower end of `5-10 min`; 2 to 4 are hours with minutes; 5 is
/// minutes alone; 6 and 7 are `1h30`.
final _duration = RegExp(
  '$_numberStart'
  '(?:(\\d{1,4})[-–])?'
  '(?:(\\d{1,4}) ?$_hourUnit'
  '(?:(?: ?and)? ?(\\d{1,2}) ?$_minuteUnit'
  '| ([0-5]\\d)(?!$_word|:|[.,]\\d| ?$_meridiem))?'
  '|(\\d{1,4}) ?$_minuteUnit'
  '|([1-4])h([0-5]\\d)(?! ?$_meridiem(?!$_word)))'
  '(?!$_word)',
  caseSensitive: false,
  unicode: true,
);

final _token = RegExp(r'\S+');
final _extension = RegExp(r'\.[a-zA-Z0-9]');

/// Words that belong to a following day, time or duration.
const _leads = {'at', 'on', 'by', 'for', 'next'};

final _asciiLetter = RegExp('[a-zA-Z]');
final _wordChar = RegExp(_word, unicode: true);
const _brackets = {'(': ')', '[': ']'};

/// Reads [text] as typed into quick capture with the [chosen] type selected.
///
/// `a :: b`, spaced on at least one side, makes a card, except in the diary: its
/// texts are private and have to stay so. Days, times and durations inside links
/// and paths are ignored. A day, time or duration changes the type only when a
/// note was chosen; a task stays a task and takes them as its due date and
/// length.
CaptureGuess parseCapture(
  String text, {
  required CaptureType chosen,
  required DateTime now,
}) {
  final input = text.trim();

  final split = chosen == CaptureType.diary ? -1 : input.indexOf(_cardMark);
  if (split >= 0) {
    final front = input.substring(0, split).trim();
    final back = input.substring(split + 2).trim();
    if (front.isNotEmpty && back.isNotEmpty) {
      return CaptureGuess(
        type: CaptureType.card,
        title: front,
        front: front,
        back: back,
        hint: 'Front and back found, so this becomes a flashcard.',
      );
    }
  }

  // Same length as [input], so positions found here apply to both.
  final readable = input.replaceAllMapped(
    _token,
    (m) => _isLink(m[0]!) ? '_' * m[0]!.length : m[0]!,
  );
  final dayMatch = _dayWord.firstMatch(readable);
  final time = _firstTime(readable);
  final duration = _firstDuration(readable);
  final hasWhen = dayMatch != null || time != null;

  var type = chosen;
  if (chosen == CaptureType.note) {
    if (hasWhen) {
      type = CaptureType.event;
    } else if (duration != null) {
      type = CaptureType.session;
    }
  }

  final usesWhen =
      hasWhen && (type == CaptureType.event || type == CaptureType.task);
  final takesMinutes =
      type == CaptureType.event ||
      type == CaptureType.task ||
      type == CaptureType.session;
  // A range of times says the length itself, even for a study session.
  final rangeMinutes = takesMinutes ? time?.minutes : null;
  final usesTime = time != null && (usesWhen || rangeMinutes != null);
  final usesDuration = duration != null && takesMinutes && rangeMinutes == null;
  final minutes = rangeMinutes ?? (usesDuration ? duration.minutes : null);

  final dayWord = dayMatch?[0]!.toLowerCase();
  Day? due;
  DateTime? start;
  String? clock;
  if (usesWhen) {
    final local = now.toLocal();
    final today = Day.of(local);
    final hour = time?.hour;
    final minute = time?.minute;
    if (dayWord != null) {
      due = _dayFor(dayWord, today);
    } else {
      final passed = hour! * 60 + minute! < local.hour * 60 + local.minute;
      due = passed ? today.addDays(1) : today;
    }
    if (hour != null) {
      start = due.at(hour, minute!);
      clock = '${_twoDigits(hour)}:${_twoDigits(minute)}';
    }
  }

  var hint = '';
  final spokenDay = dayWord == null
      ? null
      : _weekdays.contains(dayWord)
      ? '${dayWord[0].toUpperCase()}${dayWord.substring(1)}'
      : dayWord;
  if (usesWhen && type == CaptureType.task) {
    hint = 'Due ${spokenDay ?? 'at $clock'}.';
  } else if (usesWhen) {
    hint =
        'Looks like an event'
        '${spokenDay == null ? '' : ' $spokenDay'}'
        '${clock == null ? '' : ' at $clock'}'
        '. It goes to the calendar.';
  } else if (minutes != null && type == CaptureType.session) {
    final label = usesDuration ? duration.label : '$minutes-minute';
    hint = 'A $label study session for the study log.';
  }

  return CaptureGuess(
    type: type,
    title: _without(input, [
      if (usesWhen && dayMatch != null)
        (start: dayMatch.start, end: dayMatch.end),
      // A study session has no start time, so there the words stay.
      if (usesTime && type != CaptureType.session) time.span,
      if (usesDuration) duration.span,
    ]),
    start: start,
    due: due,
    minutes: minutes,
    hint: hint,
  );
}

/// `::` with a space on at least one side, so that `std::vector` is not a card.
final _cardMark = RegExp(r'(?<=\s)::|::(?=\s)');

bool _isLink(String token) {
  if (token.contains('://') || token.startsWith('www.')) return true;
  if (token.contains(r'\')) return true;
  final slash = token.indexOf('/');
  if (slash < 0) return false;
  return slash != token.lastIndexOf('/') ||
      token.startsWith('/') ||
      token.startsWith('~') ||
      token.startsWith('.') ||
      _extension.hasMatch(token);
}

typedef _Span = ({int start, int end});

/// The first time in [input]; [minutes] is set when it starts a range.
({int hour, int minute, int? minutes, _Span span})? _firstTime(String input) {
  final found = _time.allMatches(input).iterator;
  if (!found.moveNext()) return null;
  final first = found.current;
  var (hour, minute) = _clockOf(first);
  var start = first.start;
  var end = first.end;
  int? endsAt;

  final before = start < 12 ? 0 : start - 12;
  final bare = first[3] == null
      ? null
      : _bareHour.firstMatch(input.substring(before, start));
  if (bare != null) {
    // `3-4 pm`: the match is the end, and the start shares its am or pm
    // unless only the other one puts it first, as in `11-1 pm`.
    endsAt = hour * 60 + minute;
    hour = int.parse(bare[1]!) % 12 + (hour >= 12 ? 12 : 0);
    if (hour * 60 >= endsAt) hour = (hour + 12) % 24;
    minute = 0;
    start = before + bare.start;
  } else if (found.moveNext() &&
      _rangeJoin.hasMatch(input.substring(end, found.current.start))) {
    final (toHour, toMinute) = _clockOf(found.current);
    endsAt = toHour * 60 + toMinute;
    end = found.current.end;
  }

  int? minutes;
  if (endsAt != null) {
    start = _leadStart(input, start, const {'from'});
    final length = endsAt - (hour * 60 + minute);
    if (length > 0) minutes = length;
  }
  return (
    hour: hour,
    minute: minute,
    minutes: minutes,
    span: (start: start, end: end),
  );
}

(int, int) _clockOf(Match match) {
  final meridiem = match[3]?.toLowerCase();
  if (meridiem == null) return (int.parse(match[4]!), int.parse(match[5]!));
  final hour = int.parse(match[1]!) % 12 + (meridiem[0] == 'p' ? 12 : 0);
  return (hour, int.parse(match[2] ?? '0'));
}

({_Span span, int minutes, String label})? _firstDuration(String input) {
  for (final match in _duration.allMatches(input)) {
    final written = match[2] ?? match[6];
    final hours = int.parse(written ?? '0');
    final extra = match[3] ?? match[4] ?? match[5] ?? match[7];
    final minutes = hours * 60 + int.parse(extra ?? '0');
    // Nothing, or more than a day, is not a study session.
    if (minutes == 0 || minutes > 24 * 60) continue;
    final label = written != null && extra == null
        ? '$hours-hour'
        : '$minutes-minute';

    // `10-5 min` is no range, so the first number stays in the title.
    var start = match.start;
    final lower = match[1];
    final upper = int.parse(written ?? match[5] ?? '0');
    if (lower != null && int.parse(lower) >= upper) start += lower.length + 1;
    return (
      span: (start: start, end: match.end),
      minutes: minutes,
      label: label,
    );
  }
  return null;
}

Day _dayFor(String word, Day today) {
  if (word == 'today' || word == 'tonight') return today;
  if (word == 'tomorrow') return today.addDays(1);
  // The next such weekday, never today.
  final ahead = (_weekdays.indexOf(word) - today.weekday + 7) % 7;
  return today.addDays(ahead == 0 ? 7 : ahead);
}

String _twoDigits(int n) => n.toString().padLeft(2, '0');

/// [input] without the [spans] and the words leading into them, or [input]
/// itself when nothing would be left.
String _without(String input, List<_Span> spans) {
  if (spans.isEmpty) return input;
  spans.sort((a, b) => b.start - a.start);
  var title = input;
  for (final span in spans) {
    final lead = _leadStart(title, span.start, _leads);
    var left = title.substring(0, lead).trimRight();
    var right = title.substring(span.end).trimLeft();

    // Brackets go only when this removal is what emptied them.
    var l = left.length;
    var r = 0;
    while (l > 0 && r < right.length && _brackets[left[l - 1]] == right[r]) {
      l--;
      r++;
      while (l > 0 && left[l - 1].trim().isEmpty) {
        l--;
      }
      while (r < right.length && right[r].trim().isEmpty) {
        r++;
      }
    }
    left = left.substring(0, l);
    right = right.substring(r);

    if (left.isEmpty) {
      title = _stripStart(right, ',;:-–—.!?');
    } else if (right.isEmpty) {
      title = _stripEnd(left, ',;:-–—');
    } else if (',.;:!?'.contains(right[0])) {
      title = '${_stripEnd(left, ',;:-–—')}$right';
    } else {
      title = '$left $right';
    }
  }
  title = title.trim();
  return title.isEmpty ? input : title;
}

/// Where the run of [words] ending just before [start] begins. Walked by hand
/// so that very long text stays linear.
int _leadStart(String text, int start, Set<String> words) {
  var from = start;
  while (true) {
    var end = from;
    while (end > 0 && text[end - 1].trim().isEmpty) {
      end--;
    }
    if (end == from) return from;
    var begin = end;
    while (begin > 0 && _asciiLetter.hasMatch(text[begin - 1])) {
      begin--;
    }
    if (!words.contains(text.substring(begin, end).toLowerCase())) return from;
    if (begin > 0 && _wordChar.hasMatch(text[begin - 1])) return from;
    from = begin;
  }
}

String _stripStart(String text, String marks) {
  var i = 0;
  while (i < text.length && (marks.contains(text[i]) || text[i] == ' ')) {
    i++;
  }
  return text.substring(i);
}

String _stripEnd(String text, String marks) {
  var i = text.length;
  while (i > 0 && (marks.contains(text[i - 1]) || text[i - 1] == ' ')) {
    i--;
  }
  return text.substring(0, i);
}
