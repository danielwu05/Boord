import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../../ui/ui.dart' show full;
import 'day_plan.dart';

/// The calendar's filters, in order.
const filterNames = {
  Category.classes: 'Classes',
  Category.study: 'Study',
  Category.personal: 'Personal',
  Category.review: 'Reviews',
};

const nothingMatches = 'Nothing matches the filters';

/// What to call [item], which may have no title.
String itemName(PlanItem item) => switch (item) {
  _ when item.title.trim().isNotEmpty => item.title,
  PlannedEvent() => 'Untitled event',
  _ => 'Untitled',
};

/// When [item] happens, as seen on [day]: `09:00`, or `09:00–10:30` with
/// [range]. Items that cross midnight say so.
String itemTime(
  PlanItem item,
  Day day, {
  required bool time24,
  bool range = false,
}) {
  String time(DateTime t) => formatTime(t, time24: time24);
  final from = day.at(0), to = day.addDays(1).at(0);
  if (!item.start.isAfter(from) && !item.end.isBefore(to)) return 'All day';
  if (item.start.isBefore(from)) return 'Until ${time(item.end)}';
  if (item.end.isAfter(to)) return 'From ${time(item.start)}';
  if (!range || !item.end.isAfter(item.start)) return time(item.start);
  return '${time(item.start)}–${time(item.end)}';
}

/// Says that the daily [limit] leaves [waiting] reviews for later, besides the
/// [count] of the day.
String waitingText(int count, int waiting, {required int limit}) {
  final waits = waiting == 1 ? 'waits' : 'wait';
  final because = 'because of your limit of ${full(limit)} a day.';
  return count == 0
      ? 'No reviews are left today. ${full(waiting)} $waits $because'
      : '${reviews(count)}. ${full(waiting)} more $waits $because';
}

/// `1 review`, `20 reviews`.
String reviews(int count) =>
    '${full(count)} ${count == 1 ? 'review' : 'reviews'}';

/// Whether [item] is on [day] from its start to its end, or began earlier.
bool hasNoSlot(PlanItem item, Day day) =>
    item.start.isBefore(day.at(0)) ||
    itemTime(item, day, time24: true) == 'All day';

/// What the filters leave of [plan]. [off] has the categories and the ids of
/// the tags that are filtered out.
List<PlanItem> shownItems(DayPlan plan, Set<Object> off) => [
  for (final item in plan.withoutUsedWindows)
    if (!off.contains(item.category) && !item.tags.any(off.contains)) item,
];

/// The first day of the week around [day].
Day startOfWeek(Day day, WeekStart start) =>
    day.addDays(-((day.weekday - start.weekday + 7) % 7));

/// `Mon`.
String weekdayName(Day day) => DateFormat('EEE').format(day.at(12));
