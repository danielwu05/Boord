import 'package:borrd/core/day.dart';
import 'package:borrd/data/calendar_files/ics.dart';
import 'package:borrd/data/calendar_files/repeat.dart';
import 'package:borrd/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

String _file(String inner) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'
    '${inner.trim().replaceAll('\n', '\r\n')}\r\nEND:VCALENDAR\r\n';

String _event(String lines) =>
    'BEGIN:VEVENT\nUID:u\n${lines.trim()}\nEND:VEVENT';

List<IcsEvent> _read(String inner) =>
    readIcs(_file(inner), from: DateTime.utc(2026), to: DateTime.utc(2027))!;

List<String> _starts(String inner) => [
  for (final event in _read(inner)) event.start.toIso8601String(),
];

void main() {
  test('an event with all its parts', () {
    final event = _read(
      _event(r'''
SUMMARY;LANGUAGE=en:Lecture\, part 1\; intro
DTSTART;TZID=Europe/Berlin:20260701T101500
DTEND;TZID=Europe/Berlin:20260701T114500
LOCATION:Room 5
DESCRIPTION:Bring a
  pen.\nAnd paper
CATEGORIES:Maths,Uni\, hard
BEGIN:VALARM
DESCRIPTION:Reminder
TRIGGER:-PT15M
END:VALARM
'''),
    ).single;
    expect(event.title, 'Lecture, part 1; intro');
    expect(event.start, DateTime.utc(2026, 7, 1, 8, 15));
    expect(event.end, DateTime.utc(2026, 7, 1, 9, 45));
    expect(event.notes, 'Room 5\n\nBring a pen.\nAnd paper');
    expect(event.tags, ['Maths', 'Uni, hard']);
  });

  test('whole days go from midnight to midnight', () {
    final [one, two] = _read(
      '${_event('SUMMARY:a\nDTSTART;VALUE=DATE:20260301')}\n'
      '${_event('SUMMARY:b\nDTSTART;VALUE=DATE:20260401\n'
      'DTEND;VALUE=DATE:20260403')}',
    );
    expect(one.start.isAtSameMomentAs(Day(2026, 3, 1).at(0)), isTrue);
    expect(one.end.isAtSameMomentAs(Day(2026, 3, 2).at(0)), isTrue);
    expect(two.end.isAtSameMomentAs(Day(2026, 4, 3).at(0)), isTrue);
  });

  test('a weekly event keeps its local time when the clocks change', () {
    expect(
      _starts(
        _event('''
DTSTART;TZID=Europe/Berlin:20260320T100000
DURATION:PT1H
RRULE:FREQ=WEEKLY;UNTIL=20260403T080000Z
EXDATE;TZID=Europe/Berlin:20260327T100000
'''),
      ),
      ['2026-03-20T09:00:00.000Z', '2026-04-03T08:00:00.000Z'],
    );
  });

  test('one time of a repeating event can be moved or cancelled', () {
    expect(
      _starts(
        '${_event('DTSTART:20260105T100000Z\nRRULE:FREQ=DAILY;COUNT=4')}\n'
        '${_event('RECURRENCE-ID:20260106T100000Z\n'
        'DTSTART:20260106T150000Z')}\n'
        '${_event('RECURRENCE-ID:20260107T100000Z\n'
        'DTSTART:20260107T100000Z\nSTATUS:CANCELLED')}',
      ),
      [
        '2026-01-05T10:00:00.000Z',
        '2026-01-06T15:00:00.000Z',
        '2026-01-08T10:00:00.000Z',
      ],
    );
  });

  test('a zone that only the file knows', () {
    const zone = '''
BEGIN:VTIMEZONE
TZID:My Own Time
BEGIN:STANDARD
DTSTART:16010101T030000
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10
END:STANDARD
BEGIN:DAYLIGHT
DTSTART:16010101T020000
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=3
END:DAYLIGHT
END:VTIMEZONE
''';
    expect(
      _starts(
        '$zone'
        '${_event('DTSTART;TZID=My Own Time:20260115T100000')}\n'
        '${_event('DTSTART;TZID=My Own Time:20260715T100000')}',
      ),
      ['2026-01-15T09:00:00.000Z', '2026-07-15T08:00:00.000Z'],
    );
  });

  test('repeating events stay between the two ends', () {
    final found = _read(_event('DTSTART:20200101T100000Z\nRRULE:FREQ=DAILY'));
    expect(found.first.start.year, 2026);
    expect(found.length, inInclusiveRange(365, 367));
  });

  test('a broken event does not stop the others', () {
    expect(
      _starts(
        '${_event('DTSTART:soon')}\n${_event('SUMMARY:x')}\nnonsense\n'
        '${_event('DTSTART:20260105T100000Z\nRRULE:FREQ=HOURLY')}',
      ),
      ['2026-01-05T10:00:00.000Z'],
    );
    final now = DateTime.utc(2026);
    expect(readIcs('<html>', from: now, to: now), isNull);
    expect(readIcs('', from: now, to: now), isNull);
  });

  test('rules', () {
    List<int> days(String rule, {int most = 5}) => [
      for (final day in RepeatRule.parse(
        rule,
      )!.from(DateTime.utc(2026, 1, 30), end: DateTime.utc(2030)).take(most))
        day.month * 100 + day.day,
    ];
    expect(days('FREQ=MONTHLY'), [130, 330, 430, 530, 630]);
    expect(days('FREQ=MONTHLY;BYDAY=-1FR'), [130, 227, 327, 424, 529]);
    expect(days('FREQ=MONTHLY;BYMONTHDAY=-1'), [130, 131, 228, 331, 430]);
    expect(days('FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1;COUNT=3'), [
      130,
      227,
      331,
    ]);
    expect(days('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR', most: 4), [
      130,
      209,
      213,
      223,
    ]);
    expect(days('FREQ=YEARLY;BYMONTH=3;BYDAY=2SU', most: 3), [130, 308, 314]);
    expect(RepeatRule.parse('FREQ=SECONDLY'), isNull);
  });

  test('what is written can be read again', () {
    final now = DateTime(2026, 5, 6, 12); // A Wednesday.
    final text = writeIcs(
      events: [
        CalEvent(
          id: 'a',
          title: 'Été, with; signs \\ and a very long title ${'漢字' * 40}',
          notes: 'One\nTwo',
          start: DateTime.utc(2026, 5, 7, 8),
          end: DateTime.utc(2026, 5, 7, 9, 30),
          tags: const ['t', 'gone'],
        ),
        CalEvent(
          id: 'b',
          title: 'Trip',
          start: Day(2026, 6, 1).at(0),
          end: Day(2026, 6, 4).at(0),
        ),
      ],
      blocks: const [
        ScheduleBlock(id: 'w', name: 'Gym', day: 0, hour: 22, length: 3),
      ],
      tagNames: const {'t': 'Maths, hard'},
      now: now,
    );
    expect(text.split('\r\n').every((line) => line.length <= 75), isTrue);
    final found = readIcs(text, from: now, to: DateTime(2026, 5, 20))!;
    final a = found.firstWhere((e) => e.uid == 'a@borrd');
    expect(a.title, startsWith('Été, with; signs \\ and a very long title 漢字'));
    expect(a.title, endsWith('漢字'));
    expect(a.notes, 'One\nTwo');
    expect(a.tags, ['Maths, hard']);
    expect(a.end, DateTime.utc(2026, 5, 7, 9, 30));
    final b = found.firstWhere((e) => e.uid == 'b@borrd');
    expect(b.end.isAtSameMomentAs(Day(2026, 6, 4).at(0)), isTrue);
    final weekly = found.where((e) => e.uid == 'w@borrd').toList();
    expect(
      [for (final e in weekly) Day.of(e.start).key],
      ['2026-05-11', '2026-05-18'],
    );
    expect(weekly.first.end.difference(weekly.first.start).inHours, 3);
  });
}
