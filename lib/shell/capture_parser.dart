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

final _time = RegExp(
  '(?<!$_word|:|\\d[.,])'
  r'([01]?\d|2[0-3])[:h]([0-5]\d)h?'
  '(?!$_word|:\\d)',
  caseSensitive: false,
  unicode: true,
);

const _minuteUnit = 'min(?:s|utes?)?';

final _duration = RegExp(
  '(?<!$_word|:|\\d[.,])'
  '(?:(\\d{1,4}) ?(?:hours?|h)(?: ?(\\d{1,2}) ?$_minuteUnit)?'
  '|(\\d{1,4}) ?$_minuteUnit)'
  '(?!$_word)',
  caseSensitive: false,
  unicode: true,
);

/// Words that belong to a following day, time or duration.
const _leads = {'at', 'on', 'by', 'for', 'next'};

final _asciiLetter = RegExp('[a-zA-Z]');
final _wordChar = RegExp(_word, unicode: true);
final _emptyBrackets = RegExp(r'\(\s*\)|\[\s*\]');

/// Reads [text] as typed into quick capture with the [chosen] type selected.
///
/// `a :: b` always makes a card. A day, time or duration changes the type only
/// when a note was chosen; a task stays a task and takes them as its due date
/// and length.
CaptureGuess parseCapture(
  String text, {
  required CaptureType chosen,
  required DateTime now,
}) {
  final input = text.trim();

  final split = input.indexOf('::');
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

  final dayMatch = _dayWord.firstMatch(input);
  final timeMatch = _time.firstMatch(input);
  final duration = _firstDuration(input);
  final hasWhen = dayMatch != null || timeMatch != null;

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
  final usesMinutes =
      duration != null &&
      (type == CaptureType.event ||
          type == CaptureType.task ||
          type == CaptureType.session);

  final dayWord = dayMatch?[0]!.toLowerCase();
  Day? due;
  DateTime? start;
  String? clock;
  if (usesWhen) {
    final local = now.toLocal();
    final today = Day.of(local);
    final hour = timeMatch == null ? null : int.parse(timeMatch[1]!);
    final minute = timeMatch == null ? null : int.parse(timeMatch[2]!);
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
  } else if (usesMinutes && type == CaptureType.session) {
    hint = 'A ${duration.label} study session for the study log.';
  }

  return CaptureGuess(
    type: type,
    title: _without(input, [
      if (usesWhen && dayMatch != null) dayMatch,
      if (usesWhen && timeMatch != null) timeMatch,
      if (usesMinutes) duration.match,
    ]),
    start: start,
    due: due,
    minutes: usesMinutes ? duration.minutes : null,
    hint: hint,
  );
}

({Match match, int minutes, String label})? _firstDuration(String input) {
  for (final match in _duration.allMatches(input)) {
    final hours = int.parse(match[1] ?? '0');
    final extra = int.parse(match[2] ?? match[3] ?? '0');
    final minutes = hours * 60 + extra;
    // Nothing, or more than a day, is not a study session.
    if (minutes == 0 || minutes > 24 * 60) continue;
    final label = match[1] != null && match[2] == null
        ? '$hours-hour'
        : '$minutes-minute';
    return (match: match, minutes: minutes, label: label);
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

/// [input] without the [matches] and the words leading into them, or [input]
/// itself when nothing would be left.
String _without(String input, List<Match> matches) {
  if (matches.isEmpty) return input;
  matches.sort((a, b) => b.start - a.start);
  var title = input;
  for (final match in matches) {
    final left = title.substring(0, _leadStart(title, match.start)).trimRight();
    final right = title.substring(match.end).trimLeft();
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
  title = title.replaceAll(_emptyBrackets, '').trim();
  return title.isEmpty ? input : title;
}

/// Where the run of lead words ending just before [start] begins. Walked by
/// hand so that very long text stays linear.
int _leadStart(String text, int start) {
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
    if (!_leads.contains(text.substring(begin, end).toLowerCase())) return from;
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
