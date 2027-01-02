import '../core/day.dart';
import 'models.dart';

/// [events] as they fall between [from] and [to]. An [EventRepeat] gives one
/// for each of its dates, with the same id; the others are left as they are.
Iterable<CalEvent> eventsBetween(
  Iterable<CalEvent> events,
  DateTime from,
  DateTime to,
) => events.expand(
  (event) => event.repeat == null
      ? [if (touches(event, from, to)) event]
      : datesOf(event, from, to),
);

/// Whether [event] is between [from] and [to].
bool touches(CalEvent event, DateTime from, DateTime to) =>
    // The end does not belong to an event, but one without a length still has
    // a start.
    event.start.isBefore(to) &&
    (event.end.isAfter(from) || !event.start.isBefore(from));

/// The first date of [event] that is not over at [time], or null when all are.
CalEvent? nextDate(CalEvent event, DateTime time) =>
    eventsBetween([event], time, DateTime(time.year + 100)).firstOrNull;

/// The dates of a repeating [event] between [from] and [to], in order. They
/// keep the time on the clock, and a 31st is the last day of shorter months.
Iterable<CalEvent> datesOf(CalEvent event, DateTime from, DateTime to) sync* {
  final repeat = event.repeat!;
  final start = event.start.toLocal(), end = event.end.toLocal();
  final first = Day.of(start);
  final length = Day.of(end).diff(first);
  final skipped = event.skipped.toSet();
  DateTime at(Day day, DateTime time) => DateTime(
    day.year,
    day.month,
    day.date,
    time.hour,
    time.minute,
    time.second,
    time.millisecond,
  );
  // One before the first that can reach into the time asked for.
  final wanted = Day.of(from).addDays(-length);
  final passed = switch (repeat.unit) {
    RepeatUnit.day => wanted.diff(first),
    RepeatUnit.week => wanted.diff(first) ~/ 7,
    RepeatUnit.month =>
      (wanted.year - first.year) * 12 + wanted.month - first.month,
    RepeatUnit.year => wanted.year - first.year,
  };
  var step = passed ~/ repeat.every - 1;
  if (step < 0) step = 0;
  for (; ; step++) {
    final day = repeat.dayAt(first, step);
    if (repeat.until case final until? when day.compareTo(until) > 0) return;
    if (!day.at(0).isBefore(to)) return;
    if (skipped.contains(day)) continue;
    var starts = event.start, ends = event.end;
    if (step > 0) {
      starts = at(day, start).toUtc();
      ends = at(day.addDays(length), end).toUtc();
      // A clock change can turn them around.
      if (ends.isBefore(starts)) ends = starts;
    }
    final date = event.copyWith(start: starts, end: ends);
    if (touches(date, from, to)) yield date;
  }
}
