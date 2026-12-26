import '../../core/day.dart';

/// One square of the life grid: a week, or two in the last square of a year
/// that has 53 week starts.
class LifeCell {
  const LifeCell({
    required this.age,
    required this.index,
    required this.week,
    required this.first,
    required this.last,
  });

  /// Age in years, which is also the row.
  final int age;

  /// 0 to 51 within the row.
  final int index;

  /// Weeks since birth at [first], starting at 0.
  final int week;

  final Day first;
  final Day last;

  bool contains(Day day) =>
      day.compareTo(first) >= 0 && day.compareTo(last) <= 0;
}

/// A life in weeks. Weeks run without gaps from the day of birth, and each
/// belongs to the age reached on its first day.
class LifeWeeks {
  LifeWeeks._({
    required this.birth,
    required this.today,
    required this.rows,
    required this.total,
    required this.lived,
    required this.current,
    required this.nextWeek,
  });

  /// [years] is held to 1..120. A [birth] after [today] gives an empty result.
  factory LifeWeeks.compute({
    required Day birth,
    required Day today,
    required int years,
  }) {
    if (birth.compareTo(today) > 0) {
      return LifeWeeks._(
        birth: birth,
        today: today,
        rows: const [],
        total: 0,
        lived: 0,
        current: null,
        nextWeek: null,
      );
    }
    final rows = <List<LifeCell>>[];
    var week = 0;
    for (var age = 0; age < years.clamp(1, 120); age++) {
      final birthday = Day(birth.year + age + 1, birth.month, birth.date);
      rows.add(
        List.unmodifiable([
          for (var index = 0; index < 52; index++)
            () {
              final first = birth.addDays(7 * week);
              final weeks =
                  index == 51 && first.addDays(7).compareTo(birthday) < 0
                  ? 2
                  : 1;
              final cell = LifeCell(
                age: age,
                index: index,
                week: week,
                first: first,
                last: first.addDays(7 * weeks - 1),
              );
              week += weeks;
              return cell;
            }(),
        ]),
      );
    }
    final started = today.diff(birth) ~/ 7 + 1;
    LifeCell? current;
    if (started <= week) {
      for (final row in rows) {
        if (today.compareTo(row.last.last) <= 0) {
          current = row.firstWhere((cell) => cell.contains(today));
          break;
        }
      }
    }
    return LifeWeeks._(
      birth: birth,
      today: today,
      rows: List.unmodifiable(rows),
      total: week,
      lived: started < week ? started : week,
      current: current,
      nextWeek: birth.addDays(7 * started),
    );
  }

  final Day birth;
  final Day today;

  /// One row of 52 cells for each year of age.
  final List<List<LifeCell>> rows;

  /// Real weeks in the grid; more than 52 a year.
  final int total;

  /// Weeks started so far, counting the current one, up to [total].
  final int lived;

  /// The cell holding [today]; null when empty or past the last row.
  final LifeCell? current;

  /// The first day of the week after this one; null when empty.
  final Day? nextWeek;

  bool get isEmpty => rows.isEmpty;

  int get left => total - lived;

  /// Share of [total] lived, 0 to 100.
  int get percent => total == 0 ? 0 : (lived * 100 / total).round();

  /// Completed years on [day]. Someone born on 29 February gets older on
  /// 1 March in common years.
  int ageAt(Day day) {
    final beforeBirthday =
        day.month < birth.month ||
        (day.month == birth.month && day.date < birth.date);
    return day.year - birth.year - (beforeBirthday ? 1 : 0);
  }
}
