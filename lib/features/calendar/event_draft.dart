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
      category = event.category,
      tags = [...event.tags],
      startDay = Day.of(event.start),
      endDay = Day.of(event.end),
      startTime = formatTime(event.start, time24: time24),
      endTime = formatTime(event.end, time24: time24) {
    _lastStart = start;
    _first = _values;
  }

  final CalEvent event;
  final bool time24;

  String title, notes;
  Category category;

  /// Ids of its tags.
  final List<String> tags;

  /// The name of a tag that was typed but not added yet. Saving adds it.
  String newTag = '';

  /// The colour picked for it, or null for the next one.
  int? newTagColor;
  Day startDay, endDay;

  /// As typed.
  String startTime, endTime;

  late DateTime? _lastStart;
  late final List<Object?> _first;

  bool get isNew => event.id.isEmpty;

  List<Object?> get _values => [
    title,
    notes,
    category,
    startDay,
    endDay,
    startTime,
    endTime,
    newTag.trim(),
    ...tags,
  ];

  bool get isChanged => !listEquals(_values, _first);

  /// The clock times. They are in UTC only so that every hour exists.
  DateTime? get start => _clock(startDay, startTime);
  DateTime? get end => _clock(endDay, endTime);

  static DateTime? _clock(Day day, String text) {
    final time = readTime(text);
    return time == null
        ? null
        : DateTime.utc(day.year, day.month, day.date, time.hour, time.minute);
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

    final from = instant(start!, event.start), to = instant(end!, event.end);
    return event.copyWith(
      title: title.trim(),
      notes: notes,
      category: category,
      tags: [...tags],
      start: from,
      end: to.isBefore(from) ? from : to,
    );
  }
}
