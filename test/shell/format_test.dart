import 'package:borrd/core/day.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/shell/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dates follow the chosen order', () {
    final day = Day(2026, 3, 7);
    expect(formatDate(day, DateOrder.dmy), '07/03/2026');
    expect(formatDate(day, DateOrder.mdy), '03/07/2026');
    expect(formatDate(day, DateOrder.ymd), '2026-03-07');
    expect(formatShortDay(day, DateOrder.dmy), 'Sat 7 Mar');
    expect(formatLongDay(day, DateOrder.mdy), 'Saturday, March 7');
  });

  test('times in 24 and 12 hours', () {
    String both(int h, int m) =>
        '${formatTime(DateTime(2026, 1, 1, h, m), time24: true)} '
        '${formatTime(DateTime(2026, 1, 1, h, m), time24: false)}';
    expect(both(0, 5), '00:05 12:05 am');
    expect(both(12, 0), '12:00 12:00 pm');
    expect(both(15, 30), '15:30 3:30 pm');
  });

  test('reads typed times', () {
    const three = TimeOfDay(hour: 15, minute: 0);
    for (final text in ['15:00', '15h00', '1500', '15', '3 pm', '3:00PM']) {
      expect(readTime(text), three, reason: text);
    }
    expect(readTime('930'), const TimeOfDay(hour: 9, minute: 30));
    expect(readTime('12 am'), const TimeOfDay(hour: 0, minute: 0));
    for (final text in ['', '25:00', '12:60', '13 pm', '0 am', 'soon']) {
      expect(readTime(text), isNull, reason: text);
    }
  });
}
