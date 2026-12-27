import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';

const weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The id of the program of a weekday, Monday being 0. Days are only ever
/// looked up by it, since a damaged record can claim the same weekday.
String gymDayId(int weekday) => 'gym:$weekday';

/// The program of all seven days, Monday first; unsaved days are rest days.
final gymProgramProvider = Provider<List<GymDay>>((ref) {
  final days = ref.watch(gymDaysProvider);
  return List.unmodifiable([
    for (var d = 0; d < 7; d++) days.byId(gymDayId(d)) ?? GymDay(day: d),
  ]);
});

bool isTraining(GymDay day) => day.exercises.isNotEmpty;

/// The workout types that can be added in one tap, without weights, since
/// those are the user's own: the workout's name and its exercises.
const workoutTypes = {
  'Upper': (
    'Upper',
    [
      Exercise(name: 'Bench press', sets: 4, reps: 8),
      Exercise(name: 'Barbell row', sets: 4, reps: 8),
      Exercise(name: 'Overhead press', sets: 3, reps: 10),
    ],
  ),
  'Lower': (
    'Lower',
    [
      Exercise(name: 'Squat', sets: 4, reps: 6),
      Exercise(name: 'Romanian deadlift', sets: 3, reps: 10),
      Exercise(name: 'Leg press', sets: 3, reps: 12),
    ],
  ),
  'Arms': (
    'Arms',
    [
      Exercise(name: 'Biceps curls', sets: 3, reps: 12),
      Exercise(name: 'Triceps pushdowns', sets: 3, reps: 12),
      Exercise(name: 'Hammer curls', sets: 3, reps: 12),
    ],
  ),
  'Custom': (
    'New workout',
    [Exercise(name: 'New exercise', sets: 3, reps: 10)],
  ),
};

String workoutName(String name) => name.trim().isEmpty ? 'Workout' : name;

/// Typed kilograms, with a comma or a point; 0 when empty, null when wrong.
double? parseKg(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return 0;
  if (!RegExp(r'^(\d+(\.\d*)?|\.\d+)$').hasMatch(t)) return null;
  final kg = double.parse(t);
  return kg <= 10000 ? kg : null;
}

final _kg = NumberFormat('0.##', 'en');
final _total = NumberFormat('#,##0.#', 'en');

String kgText(double kg) => _kg.format(kg);

/// A total weight with every digit, such as `12,840.5`.
String totalText(double kg) => _total.format(kg);

/// Sets x reps x kg over all exercises.
double volumeOf(Iterable<Exercise> exercises) =>
    exercises.fold(0, (sum, e) => sum + e.sets * e.reps * e.kg);

Day sessionDay(GymSession s) => Day.of(s.at);

String _key(String name) => name.trim().toLowerCase();

bool sameWorkout(String a, String b) => _key(a) == _key(b);

/// The sessions of the same workout before [current]; [sessions] is newest
/// first.
Iterable<GymSession> _earlier(List<GymSession> sessions, GymSession current) =>
    sessions
        .skip(sessions.indexWhere((s) => s.id == current.id) + 1)
        .where((s) => sameWorkout(s.name, current.name));

GymSession? previousOf(List<GymSession> sessions, GymSession current) =>
    _earlier(sessions, current).firstOrNull;

/// The earlier session closest to four weeks before [current].
GymSession? fourWeeksBefore(List<GymSession> sessions, GymSession current) {
  final target = sessionDay(current).addDays(-28);
  GymSession? best;
  for (final s in _earlier(sessions, current)) {
    if (best == null ||
        sessionDay(s).diff(target).abs() <
            sessionDay(best).diff(target).abs()) {
      best = s;
    }
  }
  return best;
}

/// When a session for a day other than today is stored: at noon, or just after
/// the last one of that day, so that they keep the order they were logged in.
DateTime pastSessionTime(List<GymSession> sessions, Day day, {String? except}) {
  var at = day.at(12);
  for (final s in sessions) {
    if (s.id != except && sessionDay(s) == day && !s.at.isBefore(at)) {
      at = s.at.add(const Duration(milliseconds: 1));
    }
  }
  return at;
}

/// Each exercise of [now] with the one of the same name in [before]; a name
/// that appears twice is matched in order.
List<(Exercise, Exercise?)> pairUp(List<Exercise> now, List<Exercise> before) {
  final left = [...before];
  return [
    for (final e in now)
      () {
        final at = left.indexWhere((b) => _key(b.name) == _key(e.name));
        return (e, at < 0 ? null : left.removeAt(at));
      }(),
  ];
}

/// `Sat 26 Dec 2026`, in the order the user chose.
String dateText(Day day, DateOrder order) =>
    '${formatShortDay(day, order)} ${day.year}';

/// Exchanges the workouts of two weekdays in one commit.
void swapDays(Repos repos, GymDay a, GymDay b) {
  GymDay moved(GymDay from, int to) =>
      GymDay(day: to, name: from.name, exercises: from.exercises);
  String named(GymDay d) =>
      '${weekdayNames[d.day]} '
      '(${isTraining(d) ? workoutName(d.name) : 'rest day'})';
  repos.commit('Swapped ${named(a)} and ${named(b)}', (batch) {
    batch.save(moved(b, a.day));
    batch.save(moved(a, b.day));
  });
}

/// What is shown when a write failed.
String saveProblem(Object error) => 'This could not be saved. $error';

/// Why an Undo was refused.
class Outdated implements Exception {
  const Outdated(this.what);

  final String what;

  @override
  String toString() => '$what was changed since.';
}

/// Puts [old] back over [left], unless the day holds something else by now,
/// which an Undo must not overwrite.
void restoreDay(
  Repo<GymDay> repo,
  GymDay left,
  GymDay old, {
  required String message,
}) {
  final now = repo.get(gymDayId(left.day));
  if (now == null ||
      now.name != left.name ||
      !listEquals(now.exercises, left.exercises)) {
    throw Outdated(weekdayNames[left.day]);
  }
  repo.save(old, message: message);
}
