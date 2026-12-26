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
Map<String, String> exportMarkdown(Store store) => _Export(store).files();

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _categories = {
  Category.classes: 'Classes',
  Category.study: 'Study',
  Category.personal: 'Personal',
  Category.review: 'Reviews',
};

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

  Map<String, String> files() {
    _diary();
    _topicNotes();
    _cards();
    _tasks();
    _list('Goals', _all(RecordTypes.goal), (goal) {
      return '- ${_named(goal.title)} (${goal.percent}%)\n';
    });
    _list('Events', _all(RecordTypes.calEvent), _event);
    _schedule();
    _list('Study sessions', _all(RecordTypes.studySession), _session);
    _habits();
    _list('Gym program', _all(RecordTypes.gymDay), (day) {
      final name = day.name.isEmpty ? '' : ': ${day.name}';
      return '## ${_weekdays[day.day]}$name\n\n${_exercises(day.exercises)}';
    });
    _list('Gym log', _all(RecordTypes.gymSession), (session) {
      final name = session.name.isEmpty ? '' : ': ${session.name}';
      return '## ${_time(session.at)}$name\n\n'
          '${_exercises(session.exercises)}';
    });
    _list('Inbox', _all(RecordTypes.inboxItem), (item) {
      return '- ${item.text}\n';
    });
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

  void _cards() {
    final tags = {
      for (final tag in _all(RecordTypes.tag)) tag.id: _named(tag.name),
    };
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
        final own = [for (final id in card.tags) ?tags[id]];
        text
          ..write('## Card ${i + 1}\n\n')
          ..write(own.isEmpty ? '' : 'Tags: ${own.join(', ')}\n\n')
          ..write('**Front**\n\n${card.front}\n\n')
          ..write('**Back**\n\n${card.back}\n\n');
      }
      _files['Flashcards/${names.take(title)}.md'] = '$text';
    });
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
      '${_time(event.start)} to ${_time(event.end)}, '
      '${_categories[event.category]}\n\n'
      '${_text(event, 'notes', event.notes)}';

  void _schedule() {
    var weekday = -1;
    _list('Weekly schedule', _all(RecordTypes.scheduleBlock), (block) {
      final start = block.day == weekday
          ? ''
          : '${weekday < 0 ? '' : '\n'}## ${_weekdays[block.day]}\n\n';
      weekday = block.day;
      return '$start- ${_hour(block.hour)} to '
          '${_hour(block.hour + block.length)}: ${_named(block.name)} '
          '(${_categories[block.category]})\n';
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

  /// Signs that also exist joined to the letter before them, as one character.
  static const _signs =
      r'[\u0300-\u036f\u0653-\u0655\u093c\u09bc\u0a3c\u1161-\u11ff\u3099\u309a]';
  static final _sign = RegExp(_signs);
  static final _signed = RegExp('.$_signs+', unicode: true);
  static final _notAscii = RegExp(r'[^\u0000-\u007f]', unicode: true);

  final _keys = <String>{};
  final _shapes = <String>{};
  final _signedShapes = <String>{};

  /// A name for [title] that is valid everywhere and not used yet, without an
  /// ending.
  String take(String title) {
    final base = _safe(title);
    var name = base;
    for (var i = 2; !_add(name); i++) {
      name = '$base ($i)';
    }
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

  /// False when a file system could take [name] for one that is there already:
  /// most ignore upper and lower case, and macOS also whether an accent is a
  /// character of its own.
  bool _add(String name) {
    final key = name.toUpperCase().toLowerCase();
    // Without a table of characters it is not known which letter an accent
    // makes, so any single one is taken as possible.
    final shape = key.replaceAll(_signed, '*').replaceAll(_notAscii, '*');
    final signed = _sign.hasMatch(key);
    if (_keys.contains(key) ||
        _signedShapes.contains(shape) ||
        signed && _shapes.contains(shape)) {
      return false;
    }
    _keys.add(key);
    _shapes.add(shape);
    if (signed) _signedShapes.add(shape);
    return true;
  }
}
