import '../../core/day.dart';

/// Ticked days in a row ending today, or ending yesterday while today is still
/// open. Ticks after [today] are never reached.
int currentStreak(Set<Day> done, Day today) {
  var day = done.contains(today) ? today : today.addDays(-1);
  var count = 0;
  while (done.contains(day)) {
    count++;
    day = day.addDays(-1);
  }
  return count;
}

/// The longest run of consecutive ticked days.
int bestStreak(Set<Day> done) {
  var best = 0;
  var run = 0;
  Day? previous;
  for (final day in done.toList()..sort()) {
    run = previous != null && day.diff(previous) == 1 ? run + 1 : 1;
    if (run > best) best = run;
    previous = day;
  }
  return best;
}
