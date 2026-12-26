import 'package:borrd/core/day.dart';
import 'package:borrd/features/habits/streak.dart';
import 'package:flutter_test/flutter_test.dart';

final today = Day(2027, 1, 2);
Set<Day> ago(List<int> days) => {for (final n in days) today.addDays(-n)};

void main() {
  group('currentStreak', () {
    test('nothing ticked', () => expect(currentStreak({}, today), 0));

    test('counts back from today over the year end', () {
      expect(currentStreak(ago([0, 1, 2, 3]), today), 4);
    });

    test('counts from yesterday when today is not ticked', () {
      expect(currentStreak(ago([1, 2]), today), 2);
    });

    test('is over after a missed yesterday', () {
      expect(currentStreak(ago([2, 3, 4]), today), 0);
    });

    test('stops at a gap', () => expect(currentStreak(ago([0, 2]), today), 1));

    test('ignores the future', () {
      expect(currentStreak(ago([-1, -2]), today), 0);
      expect(currentStreak(ago([-1, 0, 1]), today), 2);
    });

    test('is not shortened by clock changes', () {
      for (final end in [
        Day(2026, 3, 12),
        Day(2026, 11, 5),
        Day(2018, 11, 8),
        Day(2019, 2, 20),
      ]) {
        final done = {for (var i = 0; i < 10; i++) end.addDays(-i)};
        expect(currentStreak(done, end), 10);
        expect(bestStreak(done), 10);
      }
    });

    test('long history', () {
      final done = {for (var i = 0; i < 2000; i++) today.addDays(-i)};
      expect(currentStreak(done, today), 2000);
      expect(bestStreak(done), 2000);
    });
  });

  group('bestStreak', () {
    test('nothing ticked', () => expect(bestStreak({}), 0));
    test('one day', () => expect(bestStreak({today}), 1));

    test('longest run, whatever the insertion order', () {
      expect(bestStreak(ago([9, 0, 7, 8, 1, 20])), 3);
    });
  });
}
