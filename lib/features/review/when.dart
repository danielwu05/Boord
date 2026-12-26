import '../../core/day.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../../ui/ui.dart';

/// `1 card`, `1,200 cards`.
String count(int n, String noun) => '${full(n)} $noun${n == 1 ? '' : 's'}';

/// `45 min`, `1 h 5 min`.
String minutesText(int minutes) {
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' $rest min'}';
}

/// How long until [due], as short as fits on a grade button: `10 min`,
/// `tomorrow`, `12 days`, `3 weeks`.
String gapText(DateTime due, DateTime now) {
  final wait = due.difference(now);
  if (wait < const Duration(hours: 1)) {
    final minutes = (wait.inSeconds / 60).ceil();
    return '${minutes < 1 ? 1 : minutes} min';
  }
  final days = Day.of(due).diff(Day.of(now));
  if (days < 1) return '${wait.inHours} h';
  if (days == 1) return 'tomorrow';
  if (days < 21) return '$days days';
  if (days < 60) return '${(days / 7).round()} weeks';
  if (days < 365) return '${(days / 30.4).round()} months';
  final years = (days / 365.25).toStringAsFixed(1);
  if (years == '1.0') return '1 year';
  final whole = years.endsWith('.0');
  return '${whole ? years.substring(0, years.length - 2) : years} years';
}

/// `tomorrow`, `in 3 days`, `on Sat 2 Jan`.
String dayText(Day day, Day today, DateOrder order) {
  final days = day.diff(today);
  if (days <= 0) return 'today';
  if (days == 1) return 'tomorrow';
  if (days < 7) return 'in $days days';
  final year = day.year == today.year ? '' : ' ${day.year}';
  return 'on ${formatShortDay(day, order)}$year';
}

/// `today`, `yesterday`, `9 days ago`.
String agoText(Day day, Day today) {
  final days = today.diff(day);
  if (days <= 0) return 'today';
  return days == 1 ? 'yesterday' : '${full(days)} days ago';
}

const gradeNames = {1: 'Again', 2: 'Hard', 3: 'Good', 4: 'Easy'};

/// How long an answer took. Null when the clock went back, or when it took more
/// than [most], because the user was then doing something else.
int? answerTime(DateTime from, DateTime to, Duration most) {
  final time = to.difference(from);
  return time.isNegative || time > most ? null : time.inMilliseconds;
}
