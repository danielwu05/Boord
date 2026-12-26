import '../../core/day.dart';
import '../record.dart';
import 'model.dart';

final _unknownDay = Day(1970, 1, 1);

/// One diary entry per day.
class DiaryEntry extends Model {
  const DiaryEntry({required this.day, this.mood, this.text = ''}) : _id = null;

  const DiaryEntry._(
    this._id, {
    required this.day,
    required this.mood,
    required this.text,
  });

  factory DiaryEntry.fromRecord(Record r) {
    final mood = r.fields['mood'];
    return DiaryEntry._(
      r.id,
      day:
          (r.id.startsWith(_prefix)
              ? readDayOrNull(r.id.substring(_prefix.length))
              : null) ??
          readDayOrNull(r.fields['day']) ??
          _unknownDay,
      mood: mood is int && mood >= 1 && mood <= 5 ? mood : null,
      text: readText(r.fields['text']),
    );
  }

  static const typeName = 'diary';
  static const _prefix = 'diary:';

  /// The id of the entry for [day].
  static String idFor(Day day) => '$_prefix$day';

  final String? _id;
  final Day day;

  /// 1 (worst) to 5 (best).
  final int? mood;
  final String text;

  @override
  String get id => _id ?? idFor(day);

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'day': day.key,
    'mood': mood,
    'text': text,
  };

  DiaryEntry copyWith({Object? mood = keep, String? text}) => DiaryEntry._(
    _id,
    day: day,
    mood: orKeep(mood, this.mood),
    text: text ?? this.text,
  );
}

class Habit extends Model {
  const Habit({required this.id, required this.name, this.order = 0});

  factory Habit.fromRecord(Record r) => Habit(
    id: r.id,
    name: readText(r.fields['name']),
    order: readInt(r.fields['order'], min: -(1 << 31)),
  );

  static const typeName = 'habit';

  @override
  final String id;
  final String name;

  /// Position in the list; lower comes first.
  final int order;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {'name': name, 'order': order};

  Habit copyWith({String? name, int? order}) =>
      Habit(id: id, name: name ?? this.name, order: order ?? this.order);
}

/// Whether a habit was done on one day.
class HabitCheck extends Model {
  const HabitCheck({required this.habitId, required this.day, this.done = true})
    : _id = null;

  const HabitCheck._(
    this._id, {
    required this.habitId,
    required this.day,
    required this.done,
  });

  factory HabitCheck.fromRecord(Record r) {
    // The habit id may itself contain a colon, so the day is taken off the end.
    final cut = r.id.lastIndexOf(':');
    final day = cut < _prefix.length
        ? null
        : readDayOrNull(r.id.substring(cut + 1));
    final fromId = day != null && r.id.startsWith(_prefix);
    return HabitCheck._(
      r.id,
      habitId: fromId
          ? r.id.substring(_prefix.length, cut)
          : readText(r.fields['habitId']),
      day: fromId ? day : readDayOrNull(r.fields['day']) ?? _unknownDay,
      done: r.fields['done'] == true,
    );
  }

  static const typeName = 'check';
  static const _prefix = 'check:';

  /// The id of the check of [habitId] on [day].
  static String idFor(String habitId, Day day) => '$_prefix$habitId:$day';

  final String? _id;
  final String habitId;
  final Day day;
  final bool done;

  @override
  String get id => _id ?? idFor(habitId, day);

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'habitId': habitId,
    'day': day.key,
    'done': done,
  };

  HabitCheck copyWith({bool? done}) =>
      HabitCheck._(_id, habitId: habitId, day: day, done: done ?? this.done);
}

/// One line of a workout. Stored inside [GymDay] and [GymSession].
class Exercise {
  const Exercise({
    required this.name,
    this.sets = 0,
    this.reps = 0,
    this.kg = 0,
  });

  factory Exercise.fromJson(Map<Object?, Object?> json) {
    final kg = json['kg'];
    return Exercise(
      name: readText(json['name']),
      sets: readInt(json['sets']),
      reps: readInt(json['reps']),
      kg: kg is num && kg.isFinite && kg > 0 ? kg.toDouble() : 0,
    );
  }

  final String name;
  final int sets;
  final int reps;
  final double kg;

  Map<String, Object?> toJson() => {
    'name': name,
    'sets': sets,
    'reps': reps,
    'kg': kg,
  };

  Exercise copyWith({String? name, int? sets, int? reps, double? kg}) =>
      Exercise(
        name: name ?? this.name,
        sets: sets ?? this.sets,
        reps: reps ?? this.reps,
        kg: kg ?? this.kg,
      );

  @override
  bool operator ==(Object other) =>
      other is Exercise &&
      other.name == name &&
      other.sets == sets &&
      other.reps == reps &&
      other.kg == kg;

  @override
  int get hashCode => Object.hash(name, sets, reps, kg);

  @override
  String toString() => '$name $sets x $reps, $kg kg';
}

List<Exercise> _readExercises(Object? value) => List.unmodifiable([
  if (value is List)
    for (final item in value)
      if (item is Map) Exercise.fromJson(item),
]);

/// The weekly program of one weekday. No exercises means a rest day.
class GymDay extends Model {
  const GymDay({required this.day, this.name = '', this.exercises = const []})
    : _id = null;

  const GymDay._(
    this._id, {
    required this.day,
    required this.name,
    required this.exercises,
  });

  factory GymDay.fromRecord(Record r) => GymDay._(
    r.id,
    day: _dayOfId(r.id) ?? readInt(r.fields['day'], max: 6),
    name: readText(r.fields['name']),
    exercises: _readExercises(r.fields['exercises']),
  );

  static const typeName = 'gymDay';
  static const _prefix = 'gym:';

  static int? _dayOfId(String id) {
    if (!id.startsWith(_prefix)) return null;
    final day = int.tryParse(id.substring(_prefix.length));
    return day != null && day >= 0 && day <= 6 ? day : null;
  }

  final String? _id;

  /// Monday is 0, Sunday is 6.
  final int day;

  /// The workout type, for example `Push`.
  final String name;
  final List<Exercise> exercises;

  @override
  String get id => _id ?? '$_prefix$day';

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'day': day,
    'name': name,
    'exercises': [for (final e in exercises) e.toJson()],
  };

  GymDay copyWith({String? name, List<Exercise>? exercises}) => GymDay._(
    _id,
    day: day,
    name: name ?? this.name,
    exercises: exercises ?? this.exercises,
  );
}

/// A workout that was done.
class GymSession extends Model {
  const GymSession({
    required this.id,
    required this.at,
    this.name = '',
    this.exercises = const [],
  });

  factory GymSession.fromRecord(Record r) => GymSession(
    id: r.id,
    at: readInstant(r.fields['at']),
    name: readText(r.fields['name']),
    exercises: _readExercises(r.fields['exercises']),
  );

  static const typeName = 'gymSession';

  @override
  final String id;
  final DateTime at;
  final String name;
  final List<Exercise> exercises;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'at': writeInstant(at),
    'name': name,
    'exercises': [for (final e in exercises) e.toJson()],
  };

  GymSession copyWith({
    DateTime? at,
    String? name,
    List<Exercise>? exercises,
  }) => GymSession(
    id: id,
    at: at ?? this.at,
    name: name ?? this.name,
    exercises: exercises ?? this.exercises,
  );
}
