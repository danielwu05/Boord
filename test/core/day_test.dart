import 'package:borrd/core/day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('key is padded and round trips', () {
    expect(Day(2026, 3, 9).key, '2026-03-09');
    expect(Day.parse('2026-03-09'), Day(2026, 3, 9));
  });

  test('refuses malformed and impossible days', () {
    for (final bad in ['2026-3-9', '2026-02-30', '2026-13-01', '', 'today']) {
      expect(() => Day.parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('adds and subtracts across months, leap days and clock changes', () {
    expect(Day(2028, 2, 28).addDays(1).key, '2028-02-29');
    expect(Day(2026, 12, 31).addDays(1).key, '2027-01-01');
    for (final start in [Day(2026, 3, 1), Day(2026, 10, 1)]) {
      var day = start;
      for (var i = 1; i <= 60; i++) {
        day = day.addDays(1);
        expect(day.diff(start), i);
        expect(Day.of(day.at(0)), day);
        expect(Day.of(day.at(23, 59)), day);
      }
    }
    expect(Day(2026, 1, 1).diff(Day(2026, 1, 3)), -2);
  });

  test('Monday is 0 and Sunday is 6', () {
    expect(Day(2026, 12, 21).weekday, 0);
    expect(Day(2026, 12, 27).weekday, 6);
  });
}
