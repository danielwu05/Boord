import 'dart:convert';

import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/day.dart';
import 'models.dart';
import 'repo.dart';
import 'store.dart';

/// Everything the user wrote, as Markdown texts by file path.
///
/// Texts are copied exactly as they were typed, so Markdown in them stays
/// Markdown and nothing is escaped. Where devices wrote different texts at once,
/// each version is there. Deleted items, settings, review grades and the history
/// are only in a backup; see `exportBackup`.
///
/// The paths are valid and different from each other on every system.
///
/// It rests between the kinds, so that the interface can draw. [onProgress] is
/// told how much is done, from 0 to 1.
Future<Map<String, String>> exportMarkdown(
  Store store, {
  void Function(double done)? onProgress,
}) => _Export(store).files(onProgress);

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _grades = {1: 'Again', 2: 'Hard', 3: 'Good', 4: 'Easy'};

class _Export {
  _Export(this._store);

  final Store _store;
  final _files = <String, String>{};
  late final _conflicts = {
    for (final conflict in _store.conflicts())
      (conflict.type, conflict.id, conflict.field): conflict.versions,
  };
  late final _topics = _all(RecordTypes.topic);
  late final _topicNames = {for (final t in _topics) t.id: _named(t.name)};

  Future<Map<String, String>> files(void Function(double done)? report) async {
    final steps = <void Function()>[
      () => _conflicts,
      _diary,
      _topicNotes,
      _cards,
      _books,
      _tasks,
      () {
        _list('Goals', _all(RecordTypes.goal), (goal) {
          return '- ${_named(goal.title)} (${goal.percent}%)\n';
        });
      },
      () {
        _list('Exams', _all(RecordTypes.exam), (exam) {
          final topics = [for (final id in exam.topics) ?_topicNames[id]];
          return '- ${exam.day}: ${_named(exam.name)}'
              '${topics.isEmpty ? '' : ' (${topics.join(', ')})'}\n';
        });
      },
      () => _list('Events', _all(RecordTypes.calEvent), _event),
      () {
        _list('Subscribed calendars', _all(RecordTypes.calFeed), (feed) {
          return '- ${_named(feed.name)}: ${feed.url}\n';
        });
      },
      _schedule,
      () => _list('Study sessions', _all(RecordTypes.studySession), _session),
      _habits,
      () {
        _list('Gym program', _all(RecordTypes.gymDay), (day) {
          final name = day.name.isEmpty ? '' : ': ${day.name}';
          return '## ${_weekdays[day.day]}$name\n\n${_exercises(day.exercises)}';
        });
      },
      () {
        _list('Gym log', _all(RecordTypes.gymSession), (session) {
          final name = session.name.isEmpty ? '' : ': ${session.name}';
          return '## ${_time(session.at)}$name\n\n'
              '${_exercises(session.exercises)}';
        });
      },
      () {
        _list('Inbox', _all(RecordTypes.inboxItem), (item) {
          return '- ${item.text}\n';
        });
      },
    ];
    for (final (i, step) in steps.indexed) {
      step();
      report?.call((i + 1) / steps.length);
      await Future<void>.delayed(Duration.zero);
    }
    return _files;
  }

  List<T> _all<T extends Model>(RecordType<T> type) =>
      [for (final record in _store.all(type.name)) type.read(record)]
        ..sort(type.compare);

  /// One file with all [items], or none when there are no items.
  void _list<T>(String title, List<T> items, String Function(T) write) {
    if (items.isEmpty) return;
    _files['$title.md'] = '# $title\n\n${items.map(write).join()}';
  }

  void _diary() {
    final names = _Names();
    for (final entry in _all(RecordTypes.diary)) {
      final mood = entry.mood == null ? '' : 'Mood: ${entry.mood} of 5\n\n';
      _files['Diary/${names.take(entry.day.key)}.md'] =
          '# ${_weekdays[entry.day.weekday]} ${entry.day}\n\n$mood'
          '${_text(entry, 'text', entry.text)}';
    }
  }

  void _topicNotes() {
    final names = _Names();
    for (final topic in _topics) {
      final first = [for (final id in topic.buildsOn) ?_topicNames[id]];
      _files['Topics/${names.take(topic.name)}.md'] =
          '# ${_named(topic.name)}\n\n'
          '${first.isEmpty ? '' : 'Builds on: ${first.join(', ')}\n\n'}'
          '${_text(topic, 'notes', topic.notes)}';
    }
  }

  late final _tagNames = {
    for (final tag in _all(RecordTypes.tag)) tag.id: _named(tag.name),
  };

  /// A line with the names of the tags with [ids], or nothing.
  String _tags(List<String> ids) {
    final names = [for (final id in ids) ?_tagNames[id]];
    return names.isEmpty ? '' : 'Tags: ${names.join(', ')}\n\n';
  }

  void _cards() {
    final decks = <String?, List<Flashcard>>{
      for (final topic in _topics) topic.id: [],
      null: [],
    };
    for (final card in _all(RecordTypes.flashcard)) {
      (decks[card.topicId] ?? decks[null]!).add(card);
    }
    final names = _Names();
    decks.forEach((topicId, cards) {
      if (cards.isEmpty) return;
      final title = _topicNames[topicId] ?? 'Cards without a topic';
      final text = StringBuffer('# $title\n\n');
      for (final (i, card) in cards.indexed) {
        text
          ..write('## Card ${i + 1}\n\n')
          ..write(_tags(card.tags))
          ..write('**Front**\n\n${card.front}\n\n')
          ..write('**Back**\n\n${card.back}\n\n');
      }
      _files['Flashcards/${names.take(title)}.md'] = '$text';
    });
  }

  /// What was marked in each book. The books themselves are files of their own.
  void _books() {
    final names = _Names();
    final marks = _all(RecordTypes.highlight);
    for (final book in _all(RecordTypes.book)) {
      final part = book.kind == BookKind.pdf ? 'Page' : 'Part';
      final text = StringBuffer('# ${_named(book.title)}\n\n')
        ..write(book.author.isEmpty ? '' : '${book.author}\n\n')
        ..write('${book.kind.name.toUpperCase()}, ${book.percent}% read\n\n');
      for (final mark in marks) {
        if (mark.bookId != book.id) continue;
        text
          ..write('## $part ${mark.place.part + 1}\n\n')
          ..write('> ${mark.text.replaceAll('\n', '\n> ')}\n\n')
          ..write(mark.note.isEmpty ? '' : '${mark.note}\n\n');
      }
      _files['Books/${names.take(_named(book.title))}.md'] = '$text';
    }
  }

  void _tasks() {
    final goals = {
      for (final goal in _all(RecordTypes.goal)) goal.id: _named(goal.title),
    };
    _list('Tasks', _all(RecordTypes.task), (task) {
      final facts = [
        if (task.due case final due?) 'due $due',
        '${task.minutes} min',
        if (task.doneAt case final done?) 'done ${_time(done)}',
        if (goals[task.goalId] case final goal?) 'goal: $goal',
      ];
      return '- [${task.doneAt == null ? ' ' : 'x'}] ${_named(task.title)} '
          '(${facts.join(', ')})\n';
    });
  }

  String _event(CalEvent event) =>
      '## ${_named(event.title)}\n\n'
      '${_time(event.start)} to ${_time(event.end)}\n\n'
      '${_repeat(event)}'
      '${_tags(event.tags)}'
      '${_text(event, 'notes', event.notes)}';

  String _repeat(CalEvent event) {
    final repeat = event.repeat;
    if (repeat == null) return '';
    final until = repeat.until == null ? '' : ' until ${repeat.until}';
    final skipped = event.skipped.isEmpty
        ? ''
        : ', but not on ${event.skipped.join(', ')}';
    return 'Repeats ${repeat.words}$until$skipped\n\n';
  }

  /// What is special about [block], in brackets, or nothing.
  String _blockFacts(ScheduleBlock block) {
    final facts = [
      if (block.reviews == BlockReviews.window) 'review window',
      for (final id in block.tags) ?_tagNames[id],
    ];
    return facts.isEmpty ? '' : ' (${facts.join(', ')})';
  }

  void _schedule() {
    var weekday = -1;
    _list('Weekly schedule', _all(RecordTypes.scheduleBlock), (block) {
      final start = block.day == weekday
          ? ''
          : '${weekday < 0 ? '' : '\n'}## ${_weekdays[block.day]}\n\n';
      weekday = block.day;
      return '$start- ${_hour(block.hour)} to '
          '${_hour(block.hour + block.length)}: ${_named(block.name)}'
          '${_blockFacts(block)}\n';
    });
  }

  String _session(StudySession session) {
    final grade = _grades[session.grade];
    return '## ${_time(session.at)}: '
        '${_topicNames[session.topicId] ?? 'Deleted topic'}\n\n'
        '${session.minutes} min${grade == null ? '' : ', graded $grade'}\n\n'
        '${_text(session, 'notes', session.notes)}';
  }

  void _habits() {
    final days = <String, List<Day>>{};
    for (final check in _all(RecordTypes.habitCheck)) {
      if (check.done) (days[check.habitId] ??= []).add(check.day);
    }
    _list('Habits', _all(RecordTypes.habit), (habit) {
      final done = days[habit.id] ?? const [];
      return '## ${_named(habit.name)}\n\n'
          '${done.isEmpty ? 'Not done yet\n' : 'Done on:\n\n'}'
          '${[for (final day in done) '- $day\n'].join()}\n';
    });
  }

  String _exercises(List<Exercise> exercises) => exercises.isEmpty
      ? 'No exercises\n\n'
      : '${[for (final e in exercises) '- ${_named(e.name)}: ${e.sets} × ${e.reps}, ${_kg(e.kg)} kg\n'].join()}\n';

  /// The [text] of a field, or every version when devices wrote different ones.
  String _text(Model item, String field, String text) {
    final versions = _conflicts[(item.type, item.id, field)];
    if (versions == null) return text.isEmpty ? '' : '$text\n\n';
    return [
      'Changed on several devices at once. Every version is below.\n\n',
      for (final (i, version) in versions.indexed)
        '**Version ${i + 1} of ${versions.length}, '
            'from ${_time(version.hlc.time)}**\n\n'
            '${switch (version.value) {
              final String text when text.isNotEmpty => text,
              _ => '(empty)',
            }}\n\n',
    ].join();
  }
}

String _named(String text) => text.trim().isEmpty ? 'Untitled' : text;

String _two(int number) => '$number'.padLeft(2, '0');

String _hour(int hour) => '${_two(hour)}:00';

/// Local time, in the order that sorts and that no country reads differently.
String _time(DateTime time) {
  if (time.millisecondsSinceEpoch <= 0) return 'Unknown time';
  final local = time.toLocal();
  return '${Day.of(local)} ${_two(local.hour)}:${_two(local.minute)}';
}

String _kg(double kg) => kg == kg.roundToDouble() ? '${kg.round()}' : '$kg';

/// Makes file names for one folder.
class _Names {
  /// Leaves room for a number, an ending and the folders above.
  static const _maxBytes = 100;

  static final _forbidden = RegExp(
    // Refused by Windows or by Android, or not visible in a list of files.
    r'[<>:"/\\|?*\u0000-\u001f\u007f-\u009f\u00ad\u200b\u200e\u200f'
    r'\u2028-\u202e\u2060-\u206f\ufeff\ufffe\uffff]',
  );
  static final _loneSurrogate = RegExp(
    r'[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]',
  );

  /// What Windows keeps for devices, also when an ending follows.
  static final _reserved = RegExp(
    r'^(con|prn|aux|nul|conin\$|conout\$|(com|lpt)[0-9¹²³])\s*(\.|$)',
    caseSensitive: false,
  );

  /// A letter with signs that may also exist joined to it, as one character.
  static final _signed = RegExp(
    r'.[\p{M}\u1160-\u11ff\ud7b0-\ud7ff]+',
    unicode: true,
  );
  static final _notAscii = RegExp(r'[^\u0000-\u007f]', unicode: true);

  /// Letters of common scripts, of which each has one spelling, and whose upper
  /// and lower case Dart knows. Any other character may be the same as another
  /// one for some file system.
  static final _known = RegExp(
    r'^['
    r'\u0000-\u024f\u1e00-\u1eff' // Latin.
    r'\u0384-\u03ff\u0400-\u0482\u048a-\u0523' // Greek and Cyrillic.
    r'\u0531-\u0586\u05d0-\u05ea\u0620-\u064a\u0660-\u06d3' // Near East.
    r'\u0900-\u093b\u093d-\u0957\u0960-\u097f' // Devanagari.
    r'\u0e00-\u0e7f\u3001-\u3029\u3041-\u3096\u30a0-\u30ff' // Thai and kana.
    r'\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7a3' // Han and Hangul.
    r'\u2010-\u2027\u20ac\u200d\ufe0f\u2600-\u27bf\u{1f000}-\u{1faff}' // Signs.
    r']*$',
    unicode: true,
  );

  final _keys = <String>{};
  final _shapes = <String>{};
  final _oddShapes = <String>{};

  /// The last number given, by what the name clashed with.
  final _last = <String, int>{};

  /// A name for [title] that is valid everywhere and not used yet, without an
  /// ending.
  String take(String title) {
    final base = _safe(title);
    if (_add(base)) return base;
    final key = _keyOf(base);
    final clash = _keys.contains(key) && _known.hasMatch(key)
        ? key
        : _shapeOf(key);
    var i = _last[clash] ?? 1;
    String name;
    do {
      name = '$base (${++i})';
    } while (!_add(name));
    _last[clash] = i;
    return name;
  }

  static String _safe(String title) {
    var name = title
        .replaceAll(_loneSurrogate, '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(_forbidden, '-');
    final short = StringBuffer();
    var bytes = 0;
    for (final character in name.characters) {
      bytes += utf8.encode(character).length;
      if (bytes > _maxBytes) break;
      short.write(character);
    }
    // Windows drops dots and spaces at the end, and a dot at the start hides
    // the file elsewhere.
    name = '$short'.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (name.isEmpty) return 'Untitled';
    return _reserved.hasMatch(name) ? '_$name' : name;
  }

  /// Without upper and lower case. Both ways, since some letters have only one.
  static String _keyOf(String name) => name
      .replaceAll('İ', 'i\u0307') // Loses its dot below.
      .toLowerCase()
      .toUpperCase()
      .toLowerCase()
      .replaceAllMapped(_special, (match) => _spelled[match[0]]!);

  /// Characters that are the same as others, which Dart does not know.
  static const _spelled = {
    'ß': 'ss',
    'ŉ': '\u02bcn',
    'ẚ': 'a\u02be',
    'և': 'եւ',
    '\u0387': '·',
    '\u037e': ';',
    '\u1fef': '`',
    'ﬀ': 'ff',
    'ﬁ': 'fi',
    'ﬂ': 'fl',
    'ﬃ': 'ffi',
    'ﬄ': 'ffl',
    'ﬅ': 'st',
    'ﬆ': 'st',
    'ﬓ': 'մն',
    'ﬔ': 'մե',
    'ﬕ': 'մի',
    'ﬖ': 'վն',
    'ﬗ': 'մխ',
  };
  static final _special = RegExp('[${_spelled.keys.join()}]');

  /// A Greek iota that may be written below the letter before it.
  static final _iota = RegExp(r'\u03b9(?!\p{M})', unicode: true);

  /// Two spellings of one name have the same shape, but so have many others.
  static String _shapeOf(String key) => key
      .replaceAll(_iota, '')
      .replaceAll(_signed, '*')
      .replaceAll(_notAscii, '*');

  /// False when a file system could take [name] for one that is there already:
  /// most ignore upper and lower case, and macOS also how a letter with signs
  /// is spelled.
  bool _add(String name) {
    final key = _keyOf(name);
    // Without a table of characters it is not known which ones are the same, so
    // odd ones count as the same as any other.
    final shape = _shapeOf(key);
    final odd = !_known.hasMatch(key);
    if (_keys.contains(key) ||
        _oddShapes.contains(shape) ||
        odd && _shapes.contains(shape)) {
      return false;
    }
    _keys.add(key);
    _shapes.add(shape);
    if (odd) _oddShapes.add(shape);
    return true;
  }
}
