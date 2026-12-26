/// A calendar day without a time or time zone.
///
/// Arithmetic uses calendar dates, never 24-hour steps, so days that are 23 or
/// 25 hours long because of daylight saving do not shift the result.
class Day implements Comparable<Day> {
  factory Day(int year, int month, int date) {
    final d = DateTime.utc(year, month, date);
    return Day._(d.year, d.month, d.day);
  }

  const Day._(this.year, this.month, this.date);

  /// The local calendar day that [time] falls on.
  factory Day.of(DateTime time) {
    final local = time.toLocal();
    return Day._(local.year, local.month, local.day);
  }

  /// Reads a `yyyy-MM-dd` [key]. Throws [FormatException] for anything else,
  /// including dates that do not exist.
  factory Day.parse(String key) {
    final m = _pattern.firstMatch(key);
    if (m == null) throw FormatException('Not a day', key);
    final day = Day(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    if (day.key != key) throw FormatException('No such day', key);
    return day;
  }

  static final _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  final int year;
  final int month;
  final int date;

  /// `yyyy-MM-dd`, which also sorts by date.
  String get key =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${date.toString().padLeft(2, '0')}';

  /// Monday is 0, Sunday is 6.
  int get weekday => _utc.weekday - 1;

  Day addDays(int days) => Day(year, month, date + days);

  /// Days from [other] to this one; negative when this day is earlier.
  int diff(Day other) => _utc.difference(other._utc).inDays;

  /// The local time [hour]:[minute] on this day.
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(year, month, date, hour, minute);

  DateTime get _utc => DateTime.utc(year, month, date);

  @override
  int compareTo(Day other) => key.compareTo(other.key);

  @override
  bool operator ==(Object other) => other is Day && other.key == key;

  @override
  int get hashCode => Object.hash(year, month, date);

  @override
  String toString() => key;
}
