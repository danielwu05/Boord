/// An RRULE of an iCalendar file.
///
/// Times are wall times, kept in UTC dates so that no clock change of this
/// device gets in between.
class RepeatRule {
  RepeatRule._(this._parts);

  /// Null for a rule that cannot be followed, such as one by the hour.
  static RepeatRule? parse(String text) {
    final parts = <String, String>{};
    for (final part in text.toUpperCase().split(';')) {
      final at = part.indexOf('=');
      if (at > 0) parts[part.substring(0, at).trim()] = part.substring(at + 1);
    }
    return const {
          'DAILY',
          'WEEKLY',
          'MONTHLY',
          'YEARLY',
        }.contains(parts['FREQ'])
        ? RepeatRule._(parts)
        : null;
  }

  final Map<String, String> _parts;

  /// The last moment, as it is in the file.
  String? get until => _parts['UNTIL'];

  List<int> _numbers(String name) => [
    for (final part in (_parts[name] ?? '').split(',')) ?int.tryParse(part),
  ];

  static const _days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  /// Weekdays from 1 for Monday, with which one of the month, or 0 for all.
  late final List<(int, int)> _byDay = [
    for (final part in (_parts['BYDAY'] ?? '').split(','))
      if (part.length >= 2)
        if (_days.indexOf(part.substring(part.length - 2)) case final day
            when day >= 0)
          (
            day + 1,
            int.tryParse(
                  part.substring(0, part.length - 2).replaceAll('+', ''),
                ) ??
                0,
          ),
  ];

  /// The times from [start] on, in order, until after [end].
  Iterable<DateTime> from(DateTime start, {required DateTime end}) sync* {
    final every = (int.tryParse(_parts['INTERVAL'] ?? '') ?? 1).clamp(1, 1000);
    var left = int.tryParse(_parts['COUNT'] ?? '') ?? -1;
    final time = start.difference(_date(start.year, start.month, start.day));
    final first = start.subtract(time);

    // The start counts, also when the rule does not hit it.
    yield start;
    if (--left == 0) return;
    for (var i = 0; i < 20000; i++) {
      final (from, days) = _period(first, i * every);
      if (from.isAfter(end)) return;
      for (final day in days) {
        final at = day.add(time);
        if (!at.isAfter(start)) continue;
        if (at.isAfter(end)) return;
        yield at;
        if (--left == 0) return;
      }
    }
  }

  static DateTime _date(int year, int month, int day) =>
      DateTime.utc(year, month, day);

  /// The days of the [step]th day, week, month or year, and when that begins.
  (DateTime, List<DateTime>) _period(DateTime first, int step) {
    final months = _numbers('BYMONTH'), monthDays = _numbers('BYMONTHDAY');
    bool inMonth(DateTime day) => months.isEmpty || months.contains(day.month);
    switch (_parts['FREQ']) {
      case 'DAILY':
        final day = first.add(Duration(days: step));
        final fits =
            inMonth(day) &&
            (monthDays.isEmpty || _isMonthDay(day, monthDays)) &&
            (_byDay.isEmpty || _byDay.any((d) => d.$1 == day.weekday));
        return (day, [if (fits) day]);
      case 'WEEKLY':
        final start = _days.indexOf(_parts['WKST'] ?? 'MO') + 1;
        final week = first.add(
          Duration(
            days: step * 7 - (first.weekday - (start < 1 ? 1 : start) + 7) % 7,
          ),
        );
        final wanted = _byDay.isEmpty
            ? {first.weekday}
            : {for (final (day, _) in _byDay) day};
        return (
          week,
          _picked([
            for (var i = 0; i < 7; i++)
              if (week.add(Duration(days: i)) case final day
                  when wanted.contains(day.weekday) && inMonth(day))
                day,
          ]),
        );
      case 'MONTHLY':
        final month = _date(first.year, first.month + step, 1);
        return (
          month,
          inMonth(month) ? _picked(_ofMonth(month, first.day, monthDays)) : [],
        );
      default:
        final year = first.year + step;
        final begin = _date(year, 1, 1);
        if (months.isEmpty && monthDays.isEmpty && _byDay.isNotEmpty) {
          return (begin, _picked(_byWeekday(begin, _date(year + 1, 1, 1))));
        }
        return (
          begin,
          _picked([
            for (final month
                in months.isNotEmpty
                    ? (months..sort())
                    : monthDays.isNotEmpty
                    ? [for (var month = 1; month <= 12; month++) month]
                    : [first.month])
              ..._ofMonth(_date(year, month, 1), first.day, monthDays),
          ]),
        );
    }
  }

  List<DateTime> _ofMonth(DateTime month, int day, List<int> monthDays) {
    final next = _date(month.year, month.month + 1, 1);
    if (_byDay.isNotEmpty) {
      return [
        for (final day in _byWeekday(month, next))
          if (monthDays.isEmpty || _isMonthDay(day, monthDays)) day,
      ];
    }
    final wanted = monthDays.isEmpty ? [day] : monthDays;
    return [
      for (var day = month; day.isBefore(next); day = _next(day))
        if (_isMonthDay(day, wanted)) day,
    ];
  }

  static DateTime _next(DateTime day) => day.add(const Duration(days: 1));

  /// Negative numbers count from the end of the month.
  static bool _isMonthDay(DateTime day, List<int> wanted) =>
      wanted.contains(day.day) ||
      wanted.contains(day.day - _date(day.year, day.month + 1, 0).day - 1);

  List<DateTime> _byWeekday(DateTime from, DateTime to) {
    final found = <DateTime>{};
    for (final (weekday, which) in _byDay) {
      final all = [
        for (
          var day = from.add(Duration(days: (weekday - from.weekday + 7) % 7));
          day.isBefore(to);
          day = day.add(const Duration(days: 7))
        )
          day,
      ];
      if (which == 0) {
        found.addAll(all);
      } else if (which.abs() <= all.length) {
        found.add(all[which > 0 ? which - 1 : all.length + which]);
      }
    }
    return found.toList()..sort();
  }

  List<DateTime> _picked(List<DateTime> days) {
    final places = _numbers('BYSETPOS');
    if (places.isEmpty) return days;
    return [
      for (final (i, day) in days.indexed)
        if (places.contains(i + 1) || places.contains(i - days.length)) day,
    ];
  }
}
