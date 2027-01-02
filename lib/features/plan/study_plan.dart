import 'package:flutter/foundation.dart';

import '../../core/day.dart';
import '../../data/models.dart';

/// When of the day to study, if there is a choice.
enum StudyTime {
  morning('Morning', 8),
  afternoon('Afternoon', 14),
  evening('Evening', 18);

  const StudyTime(this.label, this.hour);

  final String label;

  /// Where the search for free time starts.
  final int hour;
}

/// What a study plan is made from.
@immutable
class PlanSetup {
  const PlanSetup({
    this.examId,
    this.topics = const {},
    this.hours = 6,
    this.days = const {0, 1, 2, 3, 4},
    this.length = 50,
    this.time = StudyTime.afternoon,
    this.weeks = 1,
    this.tags = const [],
  });

  final String? examId;

  /// Ids of the topics to study.
  final Set<String> topics;

  /// Hours a week.
  final int hours;

  /// Weekdays, as in [Day.weekday].
  final Set<int> days;

  /// Minutes of one session.
  final int length;
  final StudyTime time;

  /// How far to plan.
  final int weeks;

  /// Ids of the tags that the events get.
  final List<String> tags;

  int get sessionsPerWeek => (hours * 60 / length).round();

  PlanSetup copyWith({
    String? Function()? examId,
    Set<String>? topics,
    int? hours,
    Set<int>? days,
    int? length,
    StudyTime? time,
    int? weeks,
    List<String>? tags,
  }) => PlanSetup(
    examId: examId == null ? this.examId : examId(),
    topics: topics ?? this.topics,
    hours: hours ?? this.hours,
    days: days ?? this.days,
    length: length ?? this.length,
    time: time ?? this.time,
    weeks: weeks ?? this.weeks,
    tags: tags ?? this.tags,
  );
}

/// A session of the plan, in local time.
typedef PlannedSession = ({String topicId, DateTime start, DateTime end});

/// Study sessions in the free time of the next days.
class StudyPlan {
  const StudyPlan(this.sessions, this.left);

  /// Spreads the sessions of [setup] over its days, from [now] for its number
  /// of weeks, but only before [until]. They never cover [events], nor weekly
  /// [blocks] unless those allow reviews, and keep to 07:00 to 23:00.
  ///
  /// [topics] are the ids to study, in the order in which they take turns.
  factory StudyPlan.of(
    PlanSetup setup, {
    required List<String> topics,
    required Iterable<CalEvent> events,
    required Iterable<ScheduleBlock> blocks,
    required DateTime now,
    Day? until,
  }) {
    final sessions = <PlannedSession>[];
    var left = 0;
    if (topics.isEmpty || setup.days.isEmpty) return const StudyPlan([], 0);
    final today = Day.of(now);
    for (var week = 0; week < setup.weeks; week++) {
      final days = [
        for (var i = 0; i < 7; i++)
          if (today.addDays(week * 7 + i) case final day
              when setup.days.contains(day.weekday) &&
                  (until == null || day.compareTo(until) < 0))
            day,
      ];
      if (days.isEmpty) continue;
      // A week that the exam cuts short gets fewer sessions.
      var open = setup.sessionsPerWeek;
      if (days.length < setup.days.length) {
        open = (open * days.length / setup.days.length).ceil();
      }
      final busy = {for (final day in days) day: _busy(day, events, blocks)};
      final counts = {for (final day in days) day: 0};
      // One session a day in turn, so that they are spread out.
      while (open > 0) {
        var placed = false;
        for (final day in days) {
          if (open == 0) break;
          if (counts[day]! * setup.length >= _mostADay) continue;
          final start = _free(day, setup, busy[day]!, now);
          if (start == null) continue;
          final end = start.add(Duration(minutes: setup.length));
          busy[day]!.add((start: start.subtract(_break), end: end.add(_break)));
          counts[day] = counts[day]! + 1;
          sessions.add((topicId: '', start: start, end: end));
          open--;
          placed = true;
        }
        if (!placed) break;
      }
      left += open;
    }
    sessions.sort((a, b) => a.start.compareTo(b.start));
    return StudyPlan([
      for (final (i, session) in sessions.indexed)
        (
          topicId: topics[i % topics.length],
          start: session.start,
          end: session.end,
        ),
    ], left);
  }

  static const _break = Duration(minutes: 10);
  static const _from = 7, _until = 23;

  /// Minutes of study in a day.
  static const _mostADay = 6 * 60;

  /// By start.
  final List<PlannedSession> sessions;

  /// How many sessions found no free time.
  final int left;

  static List<({DateTime start, DateTime end})> _busy(
    Day day,
    Iterable<CalEvent> events,
    Iterable<ScheduleBlock> blocks,
  ) {
    final from = day.at(0), to = day.addDays(1).at(0);
    return [
      for (final event in events)
        if (!event.isAllDay &&
            event.start.isBefore(to) &&
            event.end.isAfter(from))
          (start: event.start.toLocal(), end: event.end.toLocal()),
      for (final block in blocks)
        if (block.reviews != BlockReviews.allowed)
          for (final start in [day.addDays(-1), day])
            if (block.day == start.weekday)
              (
                start: start.at(block.hour),
                end: start.at(block.hour + block.length),
              ),
    ];
  }

  /// The first free time from the preferred hour on, or else the last one
  /// before it.
  static DateTime? _free(
    Day day,
    PlanSetup setup,
    List<({DateTime start, DateTime end})> busy,
    DateTime now,
  ) {
    const step = 15;
    final last = _until * 60 - setup.length;
    bool fits(int minute) {
      final start = day.at(0, minute);
      final end = day.at(0, minute + setup.length);
      return !start.isBefore(now) &&
          !busy.any((b) => b.start.isBefore(end) && start.isBefore(b.end));
    }

    final wanted = setup.time.hour * 60;
    for (var m = wanted; m <= last; m += step) {
      if (fits(m)) return day.at(0, m);
    }
    for (var m = wanted - step; m >= _from * 60; m -= step) {
      if (fits(m)) return day.at(0, m);
    }
    return null;
  }
}
