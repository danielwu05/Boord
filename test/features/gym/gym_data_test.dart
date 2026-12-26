import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/features/gym/gym_data.dart';
import 'package:flutter_test/flutter_test.dart';

GymSession session(String id, Day day, {String name = 'Push'}) =>
    GymSession(id: id, at: day.at(18), name: name);

void main() {
  test('kilograms accept a comma or a point', () {
    expect(parseKg('62,5'), 62.5);
    expect(parseKg(' 62.5 '), 62.5);
    expect(parseKg(''), 0);
    for (final bad in ['abc', '-5', '1,2,3', '1e3', 'NaN', '.', '100000']) {
      expect(parseKg(bad), isNull, reason: bad);
    }
    expect(kgText(62.5), '62.5');
    expect(kgText(60), '60');
  });

  test('volume is sets x reps x kg', () {
    expect(
      volumeOf(const [
        Exercise(name: 'a', sets: 4, reps: 8, kg: 62.5),
        Exercise(name: 'b', sets: 3, reps: 10),
      ]),
      2000,
    );
  });

  test('picks the previous and the four week session of the same workout', () {
    final today = Day(2026, 12, 26);
    final latest = session('e', today);
    final sessions = [
      latest,
      session('x', today.addDays(-1), name: 'Legs'),
      session('d', today.addDays(-7)),
      session('c', today.addDays(-30), name: ' push '),
      session('b', today.addDays(-40)),
    ];
    expect(previousOf(sessions, latest)!.id, 'd');
    expect(fourWeeksBefore(sessions, latest)!.id, 'c');
    expect(previousOf(sessions, sessions[1]), isNull);
    expect(fourWeeksBefore(sessions, sessions[1]), isNull);
  });

  test('matches exercises by name and order', () {
    final pairs = pairUp(
      const [
        Exercise(name: 'Squat', kg: 80),
        Exercise(name: 'squat', kg: 60),
        Exercise(name: 'Lunge'),
      ],
      const [Exercise(name: 'Squat', kg: 70), Exercise(name: 'Squat', kg: 50)],
    );
    expect([for (final (_, before) in pairs) before?.kg], [70, 50, null]);
  });
}
