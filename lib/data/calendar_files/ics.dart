import 'dart:convert';

import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as zones;

import '../card_files/html_text.dart';
import '../models.dart';
import 'repeat.dart';

/// An event of a calendar file.
class IcsEvent {
  const IcsEvent({
    required this.uid,
    required this.title,
    required this.start,
    required this.end,
    this.notes = '',
    this.tags = const [],
  });

  /// The same for all times of a repeating event.
  final String uid;
  final String title, notes;
  final DateTime start, end;

  /// The names of its categories.
  final List<String> tags;
}

/// Reads the events of an iCalendar file (`.ics`), by start. Each time of a
/// repeating event is one of its own, as long as it is between [from] and
/// [to]. Null when it is no calendar file.
///
/// Events without a time zone are in that of this device, and events that last
/// whole days go from midnight to midnight here. Parts that cannot be read are
/// left out.
List<IcsEvent>? readIcs(
  String text, {
  required DateTime from,
  required DateTime to,
}) {
  if (!text
      .substring(0, text.length < 2000 ? text.length : 2000)
      .toUpperCase()
      .contains('BEGIN:VCALENDAR')) {
    return null;
  }
  return _Reader(text, from, to).read();
}

typedef _Line = ({String name, Map<String, String> params, String value});

/// A moment as the file says it: a wall time in UTC fields, and its zone.
typedef _Time = ({DateTime wall, String? zone, bool isDay});

class _Reader {
  _Reader(String text, this.from, this.to) {
    final unfolded = text.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    // What BEGIN and END enclose, for each kind.
    final open = <(String, List<_Line>)>[];
    for (final raw in const LineSplitter().convert(unfolded)) {
      final line = _line(raw);
      if (line == null) continue;
      if (line.name == 'BEGIN') {
        open.add((line.value.trim().toUpperCase(), []));
      } else if (line.name == 'END') {
        if (open.isEmpty) continue;
        final (kind, lines) = open.removeLast();
        if (kind == 'VEVENT') _events.add(lines);
        if (kind == 'STANDARD' || kind == 'DAYLIGHT') _offsets.add(lines);
        if (kind == 'VTIMEZONE') {
          if (_find(lines, 'TZID') case final id?) _zones[id.value] = _offsets;
          _offsets = [];
        }
      } else if (open.isNotEmpty) {
        open.last.$2.add(line);
      }
    }
  }

  final DateTime from, to;
  final _events = <List<_Line>>[];
  var _offsets = <List<_Line>>[];
  final _zones = <String, List<List<_Line>>>{};

  static _Line? _line(String raw) {
    var quoted = false;
    final cuts = <int>[];
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (c == '"') quoted = !quoted;
      if (quoted) continue;
      if (c == ';') cuts.add(i);
      if (c != ':') continue;
      final parts = [
        for (var k = 0; k <= cuts.length; k++)
          raw.substring(
            k == 0 ? 0 : cuts[k - 1] + 1,
            k == cuts.length ? i : cuts[k],
          ),
      ];
      return (
        name: parts.first.trim().toUpperCase(),
        params: {
          for (final part in parts.skip(1))
            if (part.indexOf('=') case final at when at > 0)
              part.substring(0, at).toUpperCase(): part
                  .substring(at + 1)
                  .replaceAll('"', ''),
        },
        value: raw.substring(i + 1),
      );
    }
    return null;
  }

  static _Line? _find(List<_Line> lines, String name) {
    for (final line in lines) {
      if (line.name == name) return line;
    }
    return null;
  }

  static final _stamp = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$',
  );

  static _Time? _time(String value, [Map<String, String> params = const {}]) {
    final m = _stamp.firstMatch(value.trim());
    if (m == null) return null;
    int n(int group) => int.parse(m[group] ?? '0');
    return (
      wall: DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6)),
      zone: m[7] == null ? params['TZID'] : 'UTC',
      isDay: m[4] == null,
    );
  }

  Iterable<_Time> _times(List<_Line> lines, String name) sync* {
    for (final line in lines) {
      if (line.name != name) continue;
      for (final part in line.value.split(',')) {
        // A period gives its start first.
        if (_time(part.split('/').first, line.params) case final time?) {
          yield time;
        }
      }
    }
  }

  // Time zones.

  final _locations = <String, zones.Location?>{};
  final _changes = <String, List<(DateTime, Duration)>>{};
  static var _isReady = false;

  DateTime _instant(DateTime wall, String? zone) {
    DateTime here() => DateTime(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
    ).toUtc();
    if (zone == null) return here();
    if (zone == 'UTC') return wall;
    final location = _locations.putIfAbsent(zone, () => _location(zone));
    if (location != null) {
      return DateTime.fromMillisecondsSinceEpoch(
        zones.TZDateTime(
          location,
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
          wall.second,
        ).millisecondsSinceEpoch,
        isUtc: true,
      );
    }
    final changes = _changes[zone] ??= _changesOf(_zones[zone] ?? const []);
    if (changes.isEmpty) return here();
    var offset = changes.first.$2;
    for (final (at, to) in changes) {
      if (at.isAfter(wall)) break;
      offset = to;
    }
    return wall.subtract(offset);
  }

  /// Also finds `/some.server/Europe/Berlin`.
  static zones.Location? _location(String name) {
    if (!_isReady) {
      zones.initializeTimeZones();
      _isReady = true;
    }
    final parts = name.split('/').where((part) => part.isNotEmpty).toList();
    for (var i = 0; i < parts.length; i++) {
      final found = zones.timeZoneDatabase.locations[parts.skip(i).join('/')];
      if (found != null) return found;
    }
    return null;
  }

  /// When the offset changes, for a zone that the file describes itself.
  List<(DateTime, Duration)> _changesOf(List<List<_Line>> parts) {
    final found = <(DateTime, Duration)>[];
    for (final lines in parts) {
      final start = _times(lines, 'DTSTART').firstOrNull?.wall;
      final m = RegExp(r'^([+-])(\d{2})(\d{2})(\d{2})?')
          .firstMatch(_find(lines, 'TZOFFSETTO')?.value.trim() ?? '');
      if (start == null || m == null) continue;
      final size = Duration(
        hours: int.parse(m[2]!),
        minutes: int.parse(m[3]!),
        seconds: int.parse(m[4] ?? '0'),
      );
      final offset = m[1] == '-' ? -size : size;
      final rule = RepeatRule.parse(_find(lines, 'RRULE')?.value ?? '');
      final until = _time(rule?.until ?? '')?.wall;
      for (final at
          in rule == null
              ? [start]
              : rule.from(start, end: until ?? DateTime.utc(to.year + 2))) {
        found.add((at, offset));
      }
      for (final time in _times(lines, 'RDATE')) {
        found.add((time.wall, offset));
      }
    }
    return found..sort((a, b) => a.$1.compareTo(b.$1));
  }

  // Events.

  List<IcsEvent> read() {
    /// The times that an event of its own replaces.
    final replaced = <String, Set<DateTime>>{};
    for (final lines in _events) {
      for (final time in _times(lines, 'RECURRENCE-ID')) {
        (replaced[_uid(lines)] ??= {}).add(_instant(time.wall, time.zone));
      }
    }
    final found = <IcsEvent>[];
    for (final lines in _events) {
      if (_find(lines, 'STATUS')?.value.trim().toUpperCase() == 'CANCELLED') {
        continue;
      }
      found.addAll(_times_(lines, replaced[_uid(lines)] ?? const {}));
    }
    return found..sort((a, b) => a.start.compareTo(b.start));
  }

  static String _uid(List<_Line> lines) =>
      _find(lines, 'UID')?.value.trim() ?? '';

  Iterable<IcsEvent> _times_(List<_Line> lines, Set<DateTime> replaced) sync* {
    final start = _times(lines, 'DTSTART').firstOrNull;
    if (start == null) return;
    final end = _times(lines, 'DTEND').firstOrNull;
    final length = _duration(_find(lines, 'DURATION')?.value ?? '');
    IcsEvent at(DateTime wall) {
      final DateTime begin, close;
      if (start.isDay) {
        final days =
            end?.wall.difference(start.wall).inDays ?? length?.inDays ?? 1;
        begin = DateTime(wall.year, wall.month, wall.day);
        close = DateTime(
          wall.year,
          wall.month,
          wall.day + (days < 1 ? 1 : days),
        );
      } else {
        begin = _instant(wall, start.zone);
        final time = end != null
            ? _instant(
                end.wall,
                end.zone,
              ).difference(_instant(start.wall, start.zone))
            : length ?? Duration.zero;
        close = begin.add(time.isNegative ? Duration.zero : time);
      }
      final notes = [
        _text(_find(lines, 'LOCATION')?.value),
        _text(_find(lines, 'DESCRIPTION')?.value),
      ].where((text) => text.isNotEmpty).join('\n\n');
      return IcsEvent(
        uid: _uid(lines),
        title: _text(_find(lines, 'SUMMARY')?.value)
            .replaceAll(RegExp(r'\s+'), ' '),
        notes: notes,
        start: begin.toUtc(),
        end: close.toUtc(),
        tags: {
          for (final line in lines)
            if (line.name == 'CATEGORIES')
              for (final part in line.value.split(RegExp(r'(?<!\\),')))
                if (_text(part) case final name when name.isNotEmpty) name,
        }.toList(),
      );
    }

    final rule = RepeatRule.parse(_find(lines, 'RRULE')?.value ?? '');
    final extra = _times(lines, 'RDATE').map((time) => time.wall);
    if (_find(lines, 'RECURRENCE-ID') != null ||
        rule == null && extra.isEmpty) {
      yield at(start.wall);
      return;
    }

    final without = <DateTime>{};
    final withoutDays = <DateTime>{};
    for (final time in _times(lines, 'EXDATE')) {
      time.isDay && !start.isDay
          ? withoutDays.add(time.wall)
          : without.add(_instant(time.wall, time.zone));
    }
    final until = _time(rule?.until ?? '');
    final last = until == null
        ? null
        : until.isDay
        ? until.wall.add(const Duration(days: 1))
        : null;
    final lastInstant = until == null || until.isDay
        ? null
        : _instant(until.wall, until.zone ?? start.zone);
    final walls = {
      ...?rule?.from(start.wall, end: to.add(const Duration(days: 2))),
      if (rule == null) start.wall,
      ...extra,
    };
    for (final wall in walls) {
      final instant = _instant(wall, start.zone);
      if (without.contains(instant) ||
          replaced.contains(instant) ||
          withoutDays.contains(DateTime.utc(wall.year, wall.month, wall.day)) ||
          last != null && !wall.isBefore(last) ||
          lastInstant != null && instant.isAfter(lastInstant)) {
        continue;
      }
      final event = at(wall);
      if (event.end.isBefore(from) || event.start.isAfter(to)) continue;
      yield event;
    }
  }

  static Duration? _duration(String text) {
    final m = RegExp(
      r'^\+?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
    ).firstMatch(text.trim());
    if (m == null) return null;
    int n(int group) => int.parse(m[group] ?? '0');
    return Duration(
      days: n(1) * 7 + n(2),
      hours: n(3),
      minutes: n(4),
      seconds: n(5),
    );
  }

  static String _text(String? value) {
    final text = (value ?? '').replaceAllMapped(
      RegExp(r'\\(.)'),
      (m) => m[1] == 'n' || m[1] == 'N' ? '\n' : m[1]!,
    );
    return (RegExp(r'<[a-zA-Z/][^>]*>').hasMatch(text)
            ? textOfHtml(text)
            : text)
        .trim();
  }
}

/// The lines for the dates of a repeating event. Its times have no zone, so
/// that they stay the same on the clock, as in borrd.
List<String> _repeating(
  CalEvent event,
  String Function(DateTime time) day,
  String Function(DateTime time) wall,
) {
  final repeat = event.repeat!;
  final start = event.start.toLocal(), end = event.end.toLocal();
  final isDay = event.isAllDay;
  final type = isDay ? ';VALUE=DATE:' : ':';
  final write = isDay ? day : wall;
  // Other calendars leave months out that do not have the date.
  final leap = repeat.unit == RepeatUnit.year && start.month == 2;
  final last = (repeat.unit == RepeatUnit.month || leap) && start.day > 28
      ? [
          if (leap) 'BYMONTH=2',
          'BYMONTHDAY=${[for (var d = 28; d <= start.day; d++) d].join(',')}',
          'BYSETPOS=-1',
        ]
      : const <String>[];
  return [
    'DTSTART$type${write(start)}',
    'DTEND$type${write(end)}',
    [
      'RRULE:FREQ=${switch (repeat.unit) {
        RepeatUnit.day => 'DAILY',
        RepeatUnit.week => 'WEEKLY',
        RepeatUnit.month => 'MONTHLY',
        RepeatUnit.year => 'YEARLY',
      }}',
      if (repeat.every > 1) 'INTERVAL=${repeat.every}',
      ...last,
      if (repeat.until case final until?) 'UNTIL=${write(until.at(23, 59))}',
    ].join(';'),
    for (final skipped in event.skipped)
      'EXDATE$type${write(skipped.at(start.hour, start.minute).add(Duration(seconds: start.second)))}',
  ];
}

/// Writes an iCalendar file that other calendars can open. [blocks] repeat
/// every week from [now] on. [tagNames] has the names by id.
String writeIcs({
  required Iterable<CalEvent> events,
  Iterable<ScheduleBlock> blocks = const [],
  required Map<String, String> tagNames,
  required DateTime now,
}) {
  final out = StringBuffer();
  void line(String text) {
    // At most 75 bytes, without cutting a letter.
    var used = 0;
    for (final rune in text.runes) {
      final letter = String.fromCharCode(rune);
      final size = utf8.encode(letter).length;
      if (used + size > 75) {
        out.write('\r\n ');
        used = 1;
      }
      out.write(letter);
      used += size;
    }
    out.write('\r\n');
  }

  String text(String value) => value
      .replaceAll('\\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll(RegExp(r'\r?\n'), r'\n');
  String two(int n) => n.toString().padLeft(2, '0');
  String day(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}';
  String wall(DateTime t) =>
      '${day(t)}T${two(t.hour)}${two(t.minute)}${two(t.second)}';
  String utc(DateTime t) => '${wall(t.toUtc())}Z';

  void event(
    String id,
    String title,
    List<String> tags, {
    required List<String> times,
    String notes = '',
  }) {
    final names = [for (final id in tags) ?tagNames[id]];
    line('BEGIN:VEVENT');
    line('UID:$id@borrd');
    line('DTSTAMP:${utc(now)}');
    times.forEach(line);
    line('SUMMARY:${text(title)}');
    if (notes.trim().isNotEmpty) line('DESCRIPTION:${text(notes)}');
    if (names.isNotEmpty) line('CATEGORIES:${names.map(text).join(',')}');
    line('END:VEVENT');
  }

  line('BEGIN:VCALENDAR');
  line('VERSION:2.0');
  line('PRODID:-//borrd//borrd//EN');
  line('CALSCALE:GREGORIAN');
  for (final e in events) {
    event(
      e.id,
      e.title,
      e.tags,
      notes: e.notes,
      times: e.repeat != null
          ? _repeating(e, day, wall)
          : e.isAllDay
          ? [
              'DTSTART;VALUE=DATE:${day(e.start.toLocal())}',
              'DTEND;VALUE=DATE:${day(e.end.toLocal())}',
            ]
          : ['DTSTART:${utc(e.start)}', 'DTEND:${utc(e.end)}'],
    );
  }
  final today = now.toLocal();
  for (final block in blocks) {
    final start = DateTime(
      today.year,
      today.month,
      today.day + (block.day + 1 - today.weekday + 7) % 7,
      block.hour,
    );
    final end = DateTime(
      start.year,
      start.month,
      start.day,
      block.hour + block.length,
    );
    // Without a zone: the same hour wherever the device is, as in borrd.
    event(
      block.id,
      block.name,
      block.tags,
      times: [
        'DTSTART:${wall(start)}',
        'DTEND:${wall(end)}',
        'RRULE:FREQ=WEEKLY',
      ],
    );
  }
  line('END:VCALENDAR');
  return out.toString();
}
