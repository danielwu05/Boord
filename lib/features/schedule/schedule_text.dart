import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';

/// The hours the schedule offers: from 07:00 until 23:00.
const firstHour = 7, lastHour = 23;

/// What may happen with reviews during a block.
const reviewNames = {
  BlockReviews.none: 'Keep free',
  BlockReviews.allowed: 'Allowed',
  BlockReviews.window: 'Review window',
};

/// What [block] is: its tags, and whether it is time for reviews.
List<String> blockFacts(ScheduleBlock block, List<Tag> tags) => [
  for (final id in block.tags) ?tags.byId(id)?.name,
  if (block.reviews == BlockReviews.window) 'Review window',
];

String blockName(ScheduleBlock block) =>
    block.name.trim().isEmpty ? 'Untitled' : block.name;

String hourText(int hour, {required bool time24}) =>
    formatTime(DateTime(2000, 1, 1, hour % 24), time24: time24);

String blockTime(ScheduleBlock block, {required bool time24}) =>
    '${hourText(block.hour, time24: time24)}–'
    '${hourText(block.hour + block.length, time24: time24)}';

/// `Mon` for 0. The first of January 2024 was a Monday.
String shortWeekday(int day) =>
    DateFormat('EEE').format(DateTime(2024, 1, 1 + day, 12));

/// `Monday` for 0.
String longWeekday(int day) =>
    DateFormat('EEEE').format(DateTime(2024, 1, 1 + day, 12));

/// `Overlaps Gym, Lab on Monday.`, or null when there is nothing.
String? overlapText(ScheduleBlock block, List<ScheduleBlock> others) =>
    others.isEmpty
    ? null
    : 'Overlaps ${others.map(blockName).join(', ')} '
          'on ${longWeekday(block.day)}.';
