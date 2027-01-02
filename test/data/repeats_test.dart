import 'package:borrd/core/day.dart';
import 'package:borrd/data/calendar_files/ics.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repeats.dart';
import 'package:flutter_test/flutter_test.dart';

CalEvent event(
  DateTime start,
  DateTime end,
  EventRepeat repeat, [
  List<Day> skipped = const [],
]) => CalEvent(
  id: 'e',
  title: 'Rent',
  start: start.toUtc(),
  end: end.toUtc(),
  repeat: repeat,
  skipped: skipped,
);

CalEvent bill(Day day, EventRepeat repeat, [List<Day> skipped = const []]) =>
    event(day.at(0), day.addDays(1).at(0), repeat, skipped);

List<String> days(CalEvent event, Day from, Day to) => [
  for (final date in eventsBetween([event], from.at(0), to.at(0)))
    Day.of(date.start).key,
];

void main() {
  const monthly = EventRepeat(RepeatUnit.month);

  test('a 31st is the last day of shorter months, and comes back', () {
    final rent = bill(Day(2026, 12, 31), monthly);
    expect(days(rent, Day(2027, 1, 1), Day(2027, 6, 1)), [
      '2027-01-31',
      '2027-02-28',
      '2027-03-31',
      '2027-04-30',
      '2027-05-31',
    ]);
    final leap = bill(Day(2024, 2, 29), const EventRepeat(RepeatUnit.year));
    expect(days(leap, Day(2026, 1, 1), Day(2029, 1, 1)), [
      '2026-02-28',
      '2027-02-28',
      '2028-02-29',
    ]);
  });

  test('every few days, weeks and months, far ahead too', () {
    final start = Day(2026, 1, 5);
    CalEvent every(RepeatUnit unit, int n) =>
        bill(start, EventRepeat(unit, every: n));
    expect(days(every(RepeatUnit.day, 3), start, start.addDays(8)), [
      '2026-01-05',
      '2026-01-08',
      '2026-01-11',
    ]);
    expect(
      days(every(RepeatUnit.week, 2), start.addDays(1), start.addDays(29)),
      ['2026-01-19', '2026-02-02'],
    );
    expect(days(every(RepeatUnit.month, 3), Day(2060, 1, 1), Day(2061, 1, 1)), [
      '2060-01-05',
      '2060-04-05',
      '2060-07-05',
      '2060-10-05',
    ]);
  });

  test('any window finds the same dates as the whole time', () {
    for (final unit in RepeatUnit.values) {
      for (final n in [1, 2, 5]) {
        for (final length in [0, 1, 4]) {
          final start = Day(2026, 1, 31);
          final it = event(
            start.at(22),
            start.addDays(length).at(23),
            EventRepeat(unit, every: n, until: Day(2028, 1, 1)),
            [Day(2026, 3, 31)],
          );
          final all = datesOf(it, DateTime(2020), DateTime(2030)).toList();
          for (
            var day = Day(2026, 1, 1);
            day.year < 2029;
            day = day.addDays(9)
          ) {
            final from = day.at(0), to = day.addDays(1).at(0);
            expect(datesOf(it, from, to).toList(), [
              for (final date in all)
                if (touches(date, from, to)) date,
            ], reason: '$unit $n $length $day');
          }
        }
      }
    }
  });

  test('ends on its last date and leaves skipped ones out', () {
    final until = EventRepeat(RepeatUnit.month, until: Day(2026, 4, 5));
    final rent = bill(Day(2026, 1, 5), until, [Day(2026, 2, 5)]);
    expect(days(rent, Day(2025, 1, 1), Day(2030, 1, 1)), [
      '2026-01-05',
      '2026-03-05',
      '2026-04-05',
    ]);
    expect(nextDate(rent, DateTime(2026, 2))!.start.toLocal().month, 3);
    expect(nextDate(rent, DateTime(2026, 5)), isNull);
  });

  test('keeps its time on the clock', () {
    final gym = event(
      DateTime(2026, 1, 5, 9),
      DateTime(2026, 1, 5, 10, 30),
      const EventRepeat(RepeatUnit.week),
    );
    for (final date in datesOf(gym, DateTime(2026), DateTime(2027))) {
      expect(date.start.toLocal().hour, 9);
      expect(date.end.toLocal().minute, 30);
    }
  });

  test('is stored whole, and damage only loses the repeating', () {
    final rent = bill(
      Day(2026, 1, 5),
      EventRepeat(RepeatUnit.month, every: 3, until: Day(2027, 1, 1)),
      [Day(2026, 4, 5)],
    );
    Record record(Map<String, Object?> fields) =>
        Record(type: 'event', id: 'e', fields: fields);
    expect(CalEvent.fromRecord(record(rent.toFields())), rent);
    for (final bad in [
      3,
      'month',
      {'unit': 'hour'},
      const <Object?>[],
    ]) {
      final read = CalEvent.fromRecord(
        record({...rent.toFields(), 'repeat': bad, 'skipped': bad}),
      );
      expect(read.repeat, isNull);
      expect(read.skipped, isEmpty);
    }
    expect(EventRepeat.read({'unit': 'day', 'every': -4})!.every, 1);
  });

  test('a calendar file has the same dates', () {
    final until = Day(2028, 2, 20);
    for (final unit in RepeatUnit.values) {
      for (final first in [
        Day(2026, 1, 31),
        Day(2026, 1, 30),
        Day(2026, 1, 29),
        Day(2024, 2, 29),
        Day(2026, 1, 5),
      ]) {
        for (final n in [1, 2]) {
          final repeat = EventRepeat(unit, every: n, until: until);
          final skip = [repeat.dayAt(first, 1)];
          for (final one in [
            bill(first, repeat, skip),
            event(first.at(9, 15), first.at(10), repeat, skip),
          ]) {
            final text = writeIcs(
              events: [one],
              tagNames: const {},
              now: DateTime(2026),
            );
            final from = DateTime(2024), to = DateTime(2029);
            expect(
              [
                for (final e in readIcs(text, from: from, to: to)!)
                  (e.start.toUtc(), e.end.toUtc()),
              ],
              [for (final e in datesOf(one, from, to)) (e.start, e.end)],
              reason: '$first $unit $n\n$text',
            );
          }
        }
      }
    }
  });
}
