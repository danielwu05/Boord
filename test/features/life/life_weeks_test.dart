import 'package:borrd/core/day.dart';
import 'package:borrd/features/life/life_weeks.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every year has 52 cells that cover the calendar without gaps, and every cell
/// starts on the birth weekday.
void checkGrid(LifeWeeks life, int years) {
  expect(life.rows, hasLength(years));
  var next = life.birth;
  var weeks = 0;
  for (var age = 0; age < years; age++) {
    final row = life.rows[age];
    expect(row, hasLength(52));
    expect(life.ageAt(row.first.first), age);
    for (var i = 0; i < 52; i++) {
      final cell = row[i];
      expect(cell.age, age);
      expect(cell.index, i);
      expect(cell.week, weeks);
      expect(cell.first, next);
      expect(cell.first.weekday, life.birth.weekday);
      final length = cell.last.diff(cell.first) + 1;
      expect(length, i == 51 ? anyOf(7, 14) : 7);
      weeks += length ~/ 7;
      next = cell.last.addDays(1);
    }
    final birthday = Day(
      life.birth.year + age + 1,
      life.birth.month,
      life.birth.date,
    );
    // The next year starts with the first week on or after the birthday.
    expect(next.diff(birthday), inInclusiveRange(0, 6));
  }
  expect(life.total, weeks);
  expect(life.lived + life.left, weeks);
}

void main() {
  final birth = Day(2000, 6, 15);

  test('grid for every span and several birthdays', () {
    for (final b in [
      birth,
      Day(2000, 2, 29),
      Day(1999, 12, 31),
      Day(2001, 1, 1),
    ]) {
      for (final years in [1, 90, 120]) {
        final life = LifeWeeks.compute(
          birth: b,
          today: Day(2026, 12, 26),
          years: years,
        );
        checkGrid(life, years);
      }
    }
  });

  test('born today', () {
    final life = LifeWeeks.compute(birth: birth, today: birth, years: 90);
    expect(life.isEmpty, false);
    expect(life.lived, 1);
    expect(life.left, life.total - 1);
    expect(life.percent, 0);
    expect(life.current, same(life.rows[0][0]));
    expect(life.nextWeek, birth.addDays(7));
  });

  test('current week, percent and next week', () {
    final today = birth.addDays(7 * 100 + 6);
    final life = LifeWeeks.compute(birth: birth, today: today, years: 4);
    expect(life.lived, 101);
    expect(life.percent, (101 / life.total * 100).round());
    expect(life.current!.first, birth.addDays(700));
    expect(life.current!.last, today);
    expect(life.nextWeek, today.addDays(1));
  });

  test('the 52nd cell holds both weeks of a 53-week year', () {
    final whole = LifeWeeks.compute(birth: birth, today: birth, years: 20);
    final long = whole.rows
        .map((r) => r.last)
        .firstWhere((c) => c.last.diff(c.first) == 13);
    for (final day in [long.first, long.last]) {
      final life = LifeWeeks.compute(birth: birth, today: day, years: 20);
      expect(life.current!.first, long.first);
      expect(life.lived, day == long.first ? long.week + 1 : long.week + 2);
    }
  });

  test('older than the span', () {
    final life = LifeWeeks.compute(
      birth: birth,
      today: Day(2026, 12, 26),
      years: 1,
    );
    expect(life.current, null);
    expect(life.lived, life.total);
    expect(life.left, 0);
    expect(life.percent, 100);
    expect(life.nextWeek!.diff(Day(2026, 12, 26)), inInclusiveRange(1, 7));
    expect(life.nextWeek!.weekday, birth.weekday);
  });

  test('birth in the future is an empty result', () {
    final life = LifeWeeks.compute(
      birth: birth,
      today: birth.addDays(-1),
      years: 90,
    );
    expect(life.isEmpty, true);
    expect(life.rows, isEmpty);
    expect([life.total, life.lived, life.left, life.percent], everyElement(0));
    expect(life.current, null);
    expect(life.nextWeek, null);
  });

  test('years are held to 1..120', () {
    for (final (asked, got) in [(0, 1), (-5, 1), (121, 120), (100000, 120)]) {
      final life = LifeWeeks.compute(birth: birth, today: birth, years: asked);
      expect(life.rows, hasLength(got));
    }
  });

  test('age at a day', () {
    final life = LifeWeeks.compute(birth: birth, today: birth, years: 1);
    expect(life.ageAt(birth), 0);
    expect(life.ageAt(Day(2001, 6, 14)), 0);
    expect(life.ageAt(Day(2001, 6, 15)), 1);
    expect(life.ageAt(Day(2026, 12, 26)), 26);
  });

  test('born on 29 February: the birthday is 1 March in common years', () {
    final leap = Day(2000, 2, 29);
    final life = LifeWeeks.compute(birth: leap, today: leap, years: 10);
    expect(life.ageAt(Day(2001, 2, 28)), 0);
    expect(life.ageAt(Day(2001, 3, 1)), 1);
    expect(life.ageAt(Day(2004, 2, 28)), 3);
    expect(life.ageAt(Day(2004, 2, 29)), 4);
    checkGrid(life, 10);
  });
}
