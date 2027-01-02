import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/models/model.dart';
import '../../data/record.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import '../../shell/format.dart';

const _typeNames = {
  Task.typeName: 'Task',
  Goal.typeName: 'Goal',
  CalEvent.typeName: 'Event',
  CalFeed.typeName: 'Subscribed calendar',
  Exam.typeName: 'Exam',
  ScheduleBlock.typeName: 'Schedule block',
  InboxItem.typeName: 'Inbox item',
  PageLayout.typeName: 'Page layout',
  Topic.typeName: 'Topic',
  Flashcard.typeName: 'Flashcard',
  Tag.typeName: 'Tag',
  Review.typeName: 'Review',
  StudySession.typeName: 'Study session',
  DiaryEntry.typeName: 'Diary entry',
  Habit.typeName: 'Habit',
  HabitCheck.typeName: 'Habit check',
  GymDay.typeName: 'Gym day',
  GymSession.typeName: 'Workout',
  Book.typeName: 'Book',
  Highlight.typeName: 'Highlight',
  MailAccount.typeName: 'Mail account',
  MailMark.typeName: 'Tags of an email',
  Settings.typeName: 'Settings',
};

String typeName(String type) => _typeNames[type] ?? 'Item';

const _fieldNames = {
  'doneAt': 'Done',
  'goalId': 'Goal',
  'bookId': 'Book',
  'host': 'Server',
  'user': 'User name',
  'startTls': 'Connect with STARTTLS',
  'notifyMail': 'Notify about mail',
  'readAt': 'Last read',
  'part': 'Page or chapter',
  'readPercent': 'Read so far',
  'topicId': 'Topic',
  'habitId': 'Habit',
  'itemId': 'About',
  'at': 'Time',
  'hour': 'Starts at',
  'length': 'Hours',
  'isOn': 'On',
  'url': 'Link',
  'target': 'Target recall',
  'extraPass': 'Extra pass in the last 2 days',
  'buildsOn': 'Builds on',
  'answerMs': 'Time to answer',
  'time24': '24-hour time',
  'dailyCap': 'Most reviews a day',
  'newPerDay': 'New cards a day',
  'userName': 'Your name',
  'lifeYears': 'Years in weeks of life',
  'accent': 'Accent colour',
  'color': 'Colour',
  'colorIndex': 'Colour',
  'reviews': 'Reviews in this time',
  'classesColor': 'Colour of classes',
  'studyColor': 'Colour of study',
  'personalColor': 'Colour of personal',
  'reviewColor': 'Colour of reviews',
  'weekStart': 'Week starts on',
  'startPage': 'Open the app on',
  'useWindows': 'Reviews in review windows',
  'useFreeTime': 'Reviews in free time',
  'protectBusy': 'Blocks marked "Keep free" are left alone',
  'diaryPreviews': 'Diary text in previews',
  'notifyReviews': 'Notify about reviews',
  'notifyEvents': 'Notify about events',
  'notifyExams': 'Notify about exams',
  'notifyHabits': 'Notify about habits',
  'notifyDiary': 'Notify about the diary',
  'quietHours': 'Quiet hours',
  'tabs': 'Tab bar',
  'due': 'Due',
  'repeat': 'Repeats',
  'skipped': 'Dates left out',
  'order': 'Order',
  'sizes': 'Block sizes',
  'hidden': 'Hidden blocks',
  'quickAccess': 'Quick access',
  'confidence': 'How sure you were',
  'targetRecall': 'Target recall',
  'planningStyle': 'Planning style',
};

String fieldName(String field) => _fieldNames[field] ?? _words(field);

/// Whether a field only serves the app itself, so that showing it would say
/// nothing, such as places in a list.
bool isInternal(String type, String field) => switch ((type, field)) {
  (Habit.typeName, 'order') ||
  (PageLayout.typeName, 'page') ||
  (Book.typeName || Highlight.typeName, 'place') => true,
  _ => false,
};

/// `highContrast` as `High contrast`.
String _words(String name) {
  final spaced = name.replaceAllMapped(
    RegExp('[A-Z]'),
    (m) => ' ${m[0]!.toLowerCase()}',
  );
  return spaced.isEmpty
      ? spaced
      : spaced[0].toUpperCase() + spaced.substring(1);
}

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
const _confidences = {
  25: 'Guessing',
  50: 'Unsure',
  75: 'Fairly sure',
  95: 'Sure',
};
const _methods = {
  'card': 'Flashcard',
  'blurt': 'Write it down',
  'quiz': 'Quiz',
  'notes': 'Re-read notes',
  'rate': 'Just rate it',
  'session': 'Study session',
};
const _kinds = {
  'task': 'Task',
  'note': 'Note',
  'card': 'Flashcard',
  'event': 'Event',
  'diary': 'Diary',
  'session': 'Study session',
  'topic': 'Topic',
};

/// Blocks and events had a category, and tags a colour from a list, before tags
/// took over. The history still has those changes.
const _oldColours = [
  'Blue',
  'Orange',
  'Green',
  'Pink',
  'Purple',
  'Teal',
  'Red',
  'Gold',
  'Brown',
  'Grey',
];
const _categories = {
  'classes': 'Class',
  'study': 'Study',
  'personal': 'Personal',
  'review': 'Review',
};
final _corners = {
  0.0: 'Square',
  0.6: 'Small',
  1.0: 'Style default',
  1.6: 'Round',
};
const _sizes = {'S': 'small', 'M': 'medium', 'L': 'large'};
const _moods = {
  1: '1 of 5',
  2: '2 of 5',
  3: '3 of 5',
  4: '4 of 5',
  5: '5 of 5',
};

/// Turns stored values into words.
class FieldText {
  const FieldText(
    this._store,
    this._settings,
    this._pageTitles, [
    this._blockTitles = const {},
  ]);

  static final _defaults = const Settings().toFields();

  final Store _store;
  final Settings _settings;

  /// Page titles by id.
  final Map<String, String> _pageTitles;

  /// Titles of the blocks on each page, by page id and block key.
  final Map<String, Map<String, String>> _blockTitles;

  String day(Day day) =>
      '${formatLongDay(day, _settings.dateFormat)} ${day.year}';

  String time(DateTime time) =>
      '${day(Day.of(time))}, ${formatTime(time, time24: _settings.time24)}';

  /// What a record is called, or null when it has no name.
  String? title(String type, String id, Map<String, Object?> fields) {
    String? name(Object? value) {
      final text = readText(value).trim();
      return text.isEmpty ? null : text;
    }

    String page(String id) => _pageTitles[id] ?? _words(id);
    Day? dayAt(int cut) => cut < 0 ? null : _day(id.substring(cut + 1));
    // Its id says which habit and day it is about; the fields may not.
    HabitCheck check() =>
        HabitCheck.fromRecord(Record(type: type, id: id, fields: fields));
    return switch (type) {
      Task.typeName ||
      Goal.typeName ||
      CalEvent.typeName ||
      Book.typeName => name(fields['title']),
      Flashcard.typeName => name(fields['front']),
      MailAccount.typeName => name(fields['address']),
      MailMark.typeName => name(fields['subject']),
      InboxItem.typeName || Highlight.typeName => name(fields['text']),
      DiaryEntry.typeName => switch (dayAt(id.indexOf(':'))) {
        final d? => day(d),
        null => null,
      },
      HabitCheck.typeName => [
        ?_nameOf(Habit.typeName, check().habitId),
        if (dayAt(id.lastIndexOf(':')) case final d?) day(d),
      ].join(', '),
      Review.typeName =>
        _nameOf(Flashcard.typeName, fields['itemId']) ??
            _nameOf(Topic.typeName, fields['itemId']),
      StudySession.typeName => _nameOf(Topic.typeName, fields['topicId']),
      GymDay.typeName => [
        ?_weekday(fields['day'] ?? int.tryParse(id.split(':').last)),
        ?name(fields['name']),
      ].join(', '),
      PageLayout.typeName => page(id.substring(id.indexOf(':') + 1)),
      Settings.typeName => null,
      _ => name(fields['name']),
    };
  }

  /// [value] in words. Null when there is nothing in it. A setting without a
  /// value has its default. [id] is the record's, for the names of its blocks.
  String? value(String type, String field, Object? value, {String id = ''}) {
    if (type == Settings.typeName) {
      value ??= _defaults[field];
      if (value == null && field == 'accent') return "The style's colour";
      if (value == null && field == 'font') return "The style's font";
    }
    if (type == PageLayout.typeName) return _layout(field, value, id);
    if (value == null || value == '') return null;
    if (value is List && value.isEmpty || value is Map && value.isEmpty) {
      return null;
    }
    if (value is bool) return value ? 'Yes' : 'No';
    return switch ((type, field)) {
      (
        _,
        'colorIndex' ||
            'classesColor' ||
            'studyColor' ||
            'personalColor' ||
            'reviewColor',
      )
          when value is int =>
        _oldColours[value % _oldColours.length],
      (_, 'due') ||
      (DiaryEntry.typeName || Exam.typeName, 'day') ||
      (_, 'birthDate') => switch (_day(value)) {
        final d? => day(d),
        null => '$value',
      },
      (HabitCheck.typeName, 'day') => switch (_day(value)) {
        final d? => day(d),
        null => '$value',
      },
      (_, 'doneAt' || 'readAt' || 'at' || 'start' || 'end') =>
        switch (readInstantOrNull(value)) {
          final t? => time(t),
          null => '$value',
        },
      (_, 'day') => _weekday(value) ?? '$value',
      (ScheduleBlock.typeName, 'hour') when value is int && value < 24 =>
        formatTime(DateTime(2000, 1, 1, value), time24: _settings.time24),
      (_, 'minutes') => '$value min',
      (_, 'percent' || 'readPercent' || 'textSize' || 'target') => '$value%',
      (_, 'confidence') => _confidences[value] ?? '$value%',
      (_, 'corners') when value is num =>
        _corners[value.toDouble()] ??
            "${(value * 100).round()}% of the style's",
      (_, 'targetRecall') when value is num => '${(value * 100).round()}%',
      (_, 'answerMs') when value is num => '${(value / 1000).round()} s',
      (_, 'dailyCap') when value == 0 => 'No limit',
      (_, 'grade') => _grades[value] ?? '$value',
      (_, 'mood') => _moods[value] ?? '$value',
      (ScheduleBlock.typeName, 'reviews') => switch (value) {
        'window' => 'Review window',
        'allowed' => 'Allowed',
        _ => 'Kept free',
      },
      (_, 'part') when value is int => '${value + 1}',
      (_, 'kind') when type == Book.typeName => '$value'.toUpperCase(),
      (_, 'bookId') => _nameOf(Book.typeName, value) ?? _gone,
      (_, 'goalId') => _nameOf(Goal.typeName, value) ?? _gone,
      (_, 'topicId') => _nameOf(Topic.typeName, value) ?? _gone,
      (_, 'habitId') => _nameOf(Habit.typeName, value) ?? _gone,
      (_, 'itemId') =>
        _nameOf(Flashcard.typeName, value) ??
            _nameOf(Topic.typeName, value) ??
            _gone,
      (_, 'repeat') => switch (EventRepeat.read(value)) {
        final repeat? => [
          _words(repeat.words),
          if (repeat.until case final until?) 'until ${day(until)}',
        ].join(' '),
        null => '$value',
      },
      (_, 'skipped') when value is List => [
        for (final one in value)
          if (_day(one) case final d?) day(d),
      ].join('\n'),
      (_, 'tags') => _names(Tag.typeName, value),
      (Topic.typeName, 'buildsOn') ||
      (Exam.typeName, 'topics') => _names(Topic.typeName, value),
      (_, 'tabs' || 'quickAccess' || 'startPage') => [
        for (final id in value is List ? value : [value])
          _pageTitles['$id'] ?? _words('$id'),
      ].join(', '),
      (_, 'exercises') when value is List => [
        for (final item in value)
          if (item is Map) _exercise(Exercise.fromJson(item)),
      ].join('\n'),
      (_, 'category') => _categories[value] ?? _words('$value'),
      (_, 'theme' || 'style' || 'planningStyle' || 'weekStart') =>
        value == 'ios' ? 'iOS style' : _words('$value'),
      (_, 'method') => _methods[value] ?? _words('$value'),
      (_, 'kind') => _kinds[value] ?? _words('$value'),
      (_, 'dateFormat') => switch (value) {
        'dmy' => 'Day, month, year',
        'mdy' => 'Month, day, year',
        _ => 'Year, month, day',
      },
      _ => '$value',
    };
  }

  /// How the blocks of a page are arranged. Until the user changes that,
  /// nothing is stored.
  String? _layout(String field, Object? value, String id) {
    final titles = _blockTitles[id.substring(id.indexOf(':') + 1)] ?? const {};
    String title(Object? key) => titles[key] ?? _words('$key');
    return switch ((field, value)) {
      ('order', final List<Object?> keys) when keys.isNotEmpty =>
        keys.map(title).join(', '),
      ('order', _) => 'The usual order',
      ('sizes', final Map<Object?, Object?> sizes) when sizes.isNotEmpty => [
        for (final MapEntry(:key, :value) in sizes.entries)
          '${title(key)}: ${_sizes[value] ?? value}',
      ].join(', '),
      ('sizes', _) => 'The usual sizes',
      ('hidden', final List<Object?> keys) when keys.isNotEmpty =>
        keys.map(title).join(', '),
      ('hidden', _) => null,
      _ => value == null ? null : '$value',
    };
  }

  static const _gone = 'Something that is not here any more';

  Day? _day(Object? value) => readDayOrNull(value);

  String? _weekday(Object? value) =>
      value is int && value >= 0 && value < 7 ? _weekdays[value] : null;

  /// The name of the record [id], also when it was deleted.
  String? _nameOf(String type, Object? id) {
    if (id is! String || id.isEmpty) return null;
    final record = _store.get(type, id);
    return record == null ? null : title(type, id, record.fields);
  }

  String _names(String type, Object? ids) => [
    if (ids is List)
      for (final id in ids) _nameOf(type, id) ?? _gone,
  ].join(', ');

  static String _exercise(Exercise e) {
    final kg = e.kg == e.kg.roundToDouble() ? '${e.kg.round()}' : '${e.kg}';
    return '${e.name}: ${e.sets} sets of ${e.reps}'
        '${e.kg > 0 ? ' with $kg kg' : ''}';
  }
}
