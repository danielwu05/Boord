import 'package:flutter/foundation.dart' show listEquals;

import '../../core/day.dart';
import '../../data/models.dart';
import '../../shell/format.dart';
import '../../shell/new_tag.dart';

/// An event while it is being edited. Times are kept as the user reads them on
/// a clock, so that a clock change does not move them.
class EventDraft {
  /// Starts from [event], which is a new one while its id is empty. [notes]
  /// replaces its notes, when those have several versions.
  EventDraft(this.event, {required this.time24, String? notes})
    : title = event.title,
      notes = notes ?? event.notes,
      tags = [...event.tags],
      allDay = event.isAllDay,
      startDay = Day.of(event.start),
      endDay = Day.of(event.end).addDays(event.isAllDay ? -1 : 0),
      startTime = _time(event, event.start, 9, time24),
      endTime = _time(event, event.end, 10, time24),
      unit = event.repeat?.unit,
      every = '${event.repeat?.every ?? 1}',
      until = event.repeat?.until {
    _lastStart = start;
    _first = _values;
  }

  /// An event of whole days has no times, so these are for when it gets some.
  static String _time(CalEvent event, DateTime time, int hour, bool time24) =>
      formatTime(
        event.isAllDay ? DateTime(2000, 1, 1, hour) : time,
        time24: time24,
      );

  final CalEvent event;
  final bool time24;

  String title, notes;

  /// Ids of its tags.
  List<String> tags;

  /// The name of a tag that was typed but not added yet. Saving adds it.
  String newTag = '';

  /// The colour picked for it, or null for the next one. See [Tag.color].
  int? newTagColor;

  /// Whether it lasts from the start of [startDay] to the end of [endDay].
  bool allDay;
  Day startDay, endDay;

  /// As typed.
  String startTime, endTime;

  /// Null for an event that does not repeat.
  RepeatUnit? unit;

  /// As typed.
  String every;
  Day? until;

  late DateTime? _lastStart;
  late final List<Object?> _first;

  bool get isNew => event.id.isEmpty;

  List<Object?> get _values => [
    title,
    notes,
    startDay,
    endDay,
    startTime,
    endTime,
    allDay,
    unit,
    every,
    until,
    newTag.trim(),
    ...tags,
  ];

  bool get isChanged => !listEquals(_values, _first);

  /// The clock times. They are in UTC only so that every hour exists.
  DateTime? get start => _clock(startDay, startTime, allDay);
  DateTime? get end => _clock(endDay, endTime, allDay);

  static DateTime? _clock(Day day, String text, bool allDay) {
    if (allDay) return DateTime.utc(day.year, day.month, day.date);
    final time = readTime(text);
    return time == null
        ? null
        : DateTime.utc(day.year, day.month, day.date, time.hour, time.minute);
  }

  void setAllDay(bool value) {
    allDay = value;
    _lastStart = start;
  }

  int? get _every {
    final number = int.tryParse(every.trim());
    return number != null && number >= 1 && number <= EventRepeat.most
        ? number
        : null;
  }

  /// Call it after changing the start: the end moves along, so the event stays
  /// as long as it was.
  void moveEnd() {
    final now = start, before = _lastStart, old = end;
    if (now == null) return;
    _lastStart = now;
    if (before == null || old == null || now == before) return;
    final moved = old.add(now.difference(before));
    endDay = Day(moved.year, moved.month, moved.day);
    if (allDay) return;
    endTime = formatTime(
      DateTime(2000, 1, 1, moved.hour, moved.minute),
      time24: time24,
    );
  }

  /// Why this cannot be saved, or null.
  String? get problem {
    if (title.trim().isEmpty) return 'Give the event a title.';
    final start = this.start, end = this.end;
    if (start == null || end == null) {
      return 'Type times like ${time24 ? '14:30' : '2:30 pm'}.';
    }
    if (end.isBefore(start)) return 'The event ends before it starts.';
    if (unit != null) {
      if (_every == null) {
        return 'Type how often it repeats, from 1 to ${EventRepeat.most}.';
      }
      if (until case final until? when until.compareTo(startDay) < 0) {
        return 'The last date is before the event starts.';
      }
    }
    if (newTag.trim().length > longestTag) {
      return 'A tag can have up to $longestTag letters.';
    }
    return null;
  }

  /// The edited event. Only without a [problem].
  CalEvent get result {
    // A time that was not edited keeps its exact instant, which the clock alone
    // does not tell when an hour happens twice.
    DateTime instant(DateTime clock, DateTime old) {
      final was = old.toLocal();
      final same =
          clock ==
          DateTime.utc(was.year, was.month, was.day, was.hour, was.minute);
      return same
          ? old
          : DateTime(
              clock.year,
              clock.month,
              clock.day,
              clock.hour,
              clock.minute,
            ).toUtc();
    }

    final from = allDay ? startDay.at(0).toUtc() : instant(start!, event.start);
    final to = allDay
        ? endDay.addDays(1).at(0).toUtc()
        : instant(end!, event.end);
    return event.copyWith(
      title: title.trim(),
      notes: notes,
      tags: [...tags],
      start: from,
      end: to.isBefore(from) ? from : to,
      repeat: switch (unit) {
        final unit? => EventRepeat(unit, every: _every!, until: until),
        null => null,
      },
      skipped: unit == null ? const [] : null,
    );
  }
}
