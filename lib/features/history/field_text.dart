import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/models/model.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import '../../shell/format.dart';

const _typeNames = {
  Task.typeName: 'Task',
  Goal.typeName: 'Goal',
  CalEvent.typeName: 'Event',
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
  Settings.typeName: 'Settings',
};

String typeName(String type) => _typeNames[type] ?? 'Item';

const _fieldNames = {
  'doneAt': 'Done',
  'goalId': 'Goal',
  'topicId': 'Topic',
  'habitId': 'Habit',
  'itemId': 'About',
  'at': 'Time',
  'hour': 'Starts at',
  'length': 'Hours',
  'buildsOn': 'Builds on',
  'colorIndex': 'Colour',
  'answerMs': 'Time to answer',
  'time24': '24-hour time',
  'dailyCap': 'Most reviews a day',
  'newPerDay': 'New cards a day',
  'userName': 'Your name',
  'lifeYears': 'Years in weeks of life',
  'accent': 'Accent colour',
  'weekStart': 'Week starts on',
  'startPage': 'Open the app on',
  'useWindows': 'Reviews in review windows',
  'useFreeTime': 'Reviews in free time',
  'protectBusy': 'Classes and personal blocks stay free',
  'diaryPreviews': 'Diary text in previews',
  'tabs': 'Tab bar',
  'due': 'Due',
  'order': 'Order',
};

String fieldName(String field) => _fieldNames[field] ?? _words(field);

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
const _moods = {
  1: '1 of 5',
  2: '2 of 5',
  3: '3 of 5',
  4: '4 of 5',
  5: '5 of 5',
};

/// Turns stored values into words.
class FieldText {
  const FieldText(this._store, this._settings, this._pageTitles);

  final Store _store;
  final Settings _settings;

  /// Page titles by id.
  final Map<String, String> _pageTitles;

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
    return switch (type) {
      Task.typeName ||
      Goal.typeName ||
      CalEvent.typeName => name(fields['title']),
      Flashcard.typeName => name(fields['front']),
      InboxItem.typeName => name(fields['text']),
      DiaryEntry.typeName => switch (dayAt(id.indexOf(':'))) {
        final d? => day(d),
        null => null,
      },
      HabitCheck.typeName => [
        ?_nameOf(Habit.typeName, fields['habitId']),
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

  /// [value] in words. Null when there is nothing in it.
  String? value(String type, String field, Object? value) {
    if (value == null || value == '') return null;
    if (value is List && value.isEmpty || value is Map && value.isEmpty) {
      return null;
    }
    if (value is bool) return value ? 'Yes' : 'No';
    return switch ((type, field)) {
      (_, 'due') ||
      (DiaryEntry.typeName, 'day') ||
      (_, 'birthDate') => switch (_day(value)) {
        final d? => day(d),
        null => '$value',
      },
      (HabitCheck.typeName, 'day') => switch (_day(value)) {
        final d? => day(d),
        null => '$value',
      },
      (_, 'doneAt' || 'at' || 'start' || 'end') => switch (readInstantOrNull(
        value,
      )) {
        final t? => time(t),
        null => '$value',
      },
      (_, 'day') => _weekday(value) ?? '$value',
      (ScheduleBlock.typeName, 'hour') when value is int && value < 24 =>
        formatTime(DateTime(2000, 1, 1, value), time24: _settings.time24),
      (_, 'minutes') => '$value min',
      (_, 'percent' || 'textSize' || 'confidence') => '$value%',
      (_, 'targetRecall') when value is num => '${(value * 100).round()}%',
      (_, 'answerMs') when value is num => '${(value / 1000).round()} s',
      (_, 'dailyCap') when value == 0 => 'No limit',
      (_, 'grade') => _grades[value] ?? '$value',
      (_, 'mood') => _moods[value] ?? '$value',
      (_, 'goalId') => _nameOf(Goal.typeName, value) ?? _gone,
      (_, 'topicId') => _nameOf(Topic.typeName, value) ?? _gone,
      (_, 'habitId') => _nameOf(Habit.typeName, value) ?? _gone,
      (_, 'itemId') =>
        _nameOf(Flashcard.typeName, value) ??
            _nameOf(Topic.typeName, value) ??
            _gone,
      (Flashcard.typeName, 'tags') => _names(Tag.typeName, value),
      (Topic.typeName, 'buildsOn') => _names(Topic.typeName, value),
      (_, 'tabs' || 'quickAccess' || 'startPage' || 'page') => [
        for (final id in value is List ? value : [value])
          _pageTitles['$id'] ?? _words('$id'),
      ].join(', '),
      (PageLayout.typeName, 'order' || 'hidden') when value is List =>
        value.map((key) => _words('$key')).join(', '),
      (PageLayout.typeName, 'sizes') when value is Map => [
        for (final MapEntry(:key, :value) in value.entries)
          '${_words('$key')} $value',
      ].join(', '),
      (_, 'exercises') when value is List => [
        for (final item in value)
          if (item is Map) _exercise(Exercise.fromJson(item)),
      ].join('\n'),
      (_, 'category' || 'theme' || 'style' || 'planningStyle' || 'weekStart') =>
        value == 'ios' ? 'iOS style' : _words('$value'),
      (_, 'method' || 'kind') => _words('$value'),
      (_, 'dateFormat') => switch (value) {
        'dmy' => 'Day, month, year',
        'mdy' => 'Month, day, year',
        _ => 'Year, month, day',
      },
      _ => '$value',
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
