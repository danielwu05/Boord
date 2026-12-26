import 'package:borrd/core/day.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/review/when.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 26, 12);

  test('gaps on the grade buttons', () {
    String gap(Duration wait) => gapText(now.add(wait), now);
    expect(gap(const Duration(minutes: 1)), '1 min');
    expect(gap(const Duration(minutes: 5, seconds: 30)), '6 min');
    expect(gap(const Duration(hours: 5)), '5 h');
    expect(gap(const Duration(days: 1)), 'tomorrow');
    expect(gap(const Duration(days: 12)), '12 days');
    expect(gap(const Duration(days: 22)), '3 weeks');
    expect(gap(const Duration(days: 91)), '3 months');
    expect(gap(const Duration(days: 365)), '1 year');
    expect(gap(const Duration(days: 913)), '2.5 years');
  });

  test('a gap of minutes past midnight is not a day', () {
    final late = DateTime(2026, 12, 26, 23, 55);
    expect(gapText(late.add(const Duration(minutes: 10)), late), '10 min');
  });

  test('days', () {
    final today = Day.of(now);
    String text(int days) => dayText(today.addDays(days), today, DateOrder.dmy);
    expect(text(1), 'tomorrow');
    expect(text(3), 'in 3 days');
    expect(text(7), 'on Sat 2 Jan 2027');
    expect(agoText(today.addDays(-1), today), 'yesterday');
    expect(agoText(today.addDays(-9), today), '9 days ago');
  });

  test('minutes and counts', () {
    expect(minutesText(59), '59 min');
    expect(minutesText(60), '1 h');
    expect(minutesText(75), '1 h 15 min');
    expect(count(1, 'card'), '1 card');
    expect(count(1200, 'card'), '1,200 cards');
  });

  test('answer times only when they are plausible', () {
    const most = Duration(minutes: 5);
    int? time(Duration d) => answerTime(now, now.add(d), most);
    expect(time(const Duration(seconds: 4)), 4000);
    expect(time(const Duration(minutes: 6)), isNull);
    expect(time(const Duration(seconds: -4)), isNull);
  });
}
