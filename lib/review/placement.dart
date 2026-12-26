import 'dart:math';

import '../core/day.dart';
import '../data/models.dart';

/// A stretch of review time, in local time.
class PlacedReview {
  const PlacedReview({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  int get minutes => end.difference(start).inMinutes;

  @override
  bool operator ==(Object other) =>
      other is PlacedReview && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '$start - $end';
}

const _freeFrom = 7;
const _freeUntil = 23;

/// Finds time on [day] for [minutes] of reviews, earliest first.
///
/// Review windows (schedule blocks of category review) are filled first, then
/// free time from 07:00 to 23:00. Events are never covered. Classes and
/// personal blocks are left alone while [protectBusy] is on; study blocks may
/// be used, since reviewing is studying. Nothing starts before [notBefore].
///
/// Returns only what fits; see [unplacedMinutes] for the rest.
List<PlacedReview> placeReviews({
  required Day day,
  required int minutes,
  required Iterable<ScheduleBlock> blocks,
  required Iterable<CalEvent> events,
  required bool useWindows,
  required bool useFreeTime,
  required bool protectBusy,
  DateTime? notBefore,
}) {
  final windows = <PlacedReview>[];
  final busy = <PlacedReview>[
    for (final e in events)
      PlacedReview(start: e.start.toLocal(), end: e.end.toLocal()),
    if (notBefore != null)
      PlacedReview(
        start: DateTime.fromMillisecondsSinceEpoch(0),
        end: notBefore.toLocal(),
      ),
  ];
  for (final b in blocks) {
    // A block from the day before can run past midnight into this one.
    for (final from in [day.addDays(-1), day]) {
      if (b.day != from.weekday) continue;
      final time = PlacedReview(
        start: from.at(b.hour),
        end: from.at(b.hour + b.length),
      );
      switch (b.category) {
        case Category.review:
          windows.add(time);
        case Category.classes || Category.personal:
          if (protectBusy) busy.add(time);
        case Category.study:
          break;
      }
    }
  }

  final today = PlacedReview(start: day.at(0), end: day.addDays(1).at(0));
  final awake = PlacedReview(start: day.at(_freeFrom), end: day.at(_freeUntil));
  final placed = <PlacedReview>[];
  var left = minutes;
  void fill(List<PlacedReview> gaps) {
    for (final gap in gaps) {
      final start = _wholeMinute(gap.start);
      final use = min(left, gap.end.difference(start).inMinutes);
      if (use <= 0) continue;
      placed.add(
        PlacedReview(
          start: start,
          end: start.add(Duration(minutes: use)),
        ),
      );
      left -= use;
    }
  }

  if (useWindows) {
    // What is left of the day after removing everything outside the windows.
    fill(
      _without(
        [today],
        [
          ...busy,
          ..._without([today], windows),
        ],
      ),
    );
  }
  if (useFreeTime) {
    fill(_without([awake], [...busy, if (useWindows) ...windows]));
  }
  return _joined(placed);
}

/// How many of [minutes] did not fit in [placed].
int unplacedMinutes(int minutes, List<PlacedReview> placed) =>
    max(0, minutes - placed.fold(0, (sum, p) => sum + p.minutes));

/// [spans], in order, with every part that [removed] covers cut out.
List<PlacedReview> _without(
  List<PlacedReview> spans,
  List<PlacedReview> removed,
) {
  var rest = spans;
  for (final cut in removed) {
    if (!cut.end.isAfter(cut.start)) continue;
    rest = [
      for (final s in rest)
        if (!cut.end.isAfter(s.start) || !cut.start.isBefore(s.end))
          s
        else ...[
          if (cut.start.isAfter(s.start))
            PlacedReview(start: s.start, end: cut.start),
          if (cut.end.isBefore(s.end)) PlacedReview(start: cut.end, end: s.end),
        ],
    ];
  }
  return rest;
}

/// Sorts [spans] and joins those that touch.
List<PlacedReview> _joined(List<PlacedReview> spans) {
  final result = <PlacedReview>[];
  for (final s in spans..sort((a, b) => a.start.compareTo(b.start))) {
    if (result.isNotEmpty && result.last.end == s.start) {
      result.add(PlacedReview(start: result.removeLast().start, end: s.end));
    } else {
      result.add(s);
    }
  }
  return result;
}

DateTime _wholeMinute(DateTime time) {
  final over = Duration(
    seconds: time.second,
    milliseconds: time.millisecond,
    microseconds: time.microsecond,
  );
  return over == Duration.zero
      ? time
      : time.add(const Duration(minutes: 1) - over);
}
