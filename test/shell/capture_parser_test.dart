import 'package:borrd/core/day.dart';
import 'package:borrd/shell/capture_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wednesday 30 December 2026, 10:00.
final now = DateTime(2026, 12, 30, 10);
final today = Day(2026, 12, 30);
final tomorrow = Day(2026, 12, 31);

CaptureGuess parse(String text, [CaptureType chosen = CaptureType.note]) =>
    parseCapture(text, chosen: chosen, now: now);

void main() {
  group('plain text', () {
    test('keeps the chosen type, trimmed', () {
      for (final type in CaptureType.values) {
        final g = parse('  Idea for the essay intro  ', type);
        expect(g.type, type);
        expect(g.title, 'Idea for the essay intro');
        expect([
          g.front,
          g.back,
          g.start,
          g.due,
          g.minutes,
        ], everyElement(null));
        expect(g.hint, '');
      }
    });

    test('empty and blank text', () {
      expect(parse('').title, '');
      expect(parse('   ').title, '');
    });
  });

  group('cards', () {
    test('a :: b is a card with trimmed sides, unless Diary was chosen', () {
      for (final type in CaptureType.values) {
        if (type == CaptureType.diary) continue;
        final g = parse('  apprendre ::  to learn ', type);
        expect(g.type, CaptureType.card);
        expect(g.front, 'apprendre');
        expect(g.back, 'to learn');
        expect(g.title, 'apprendre');
        expect(g.hint, 'Front and back found, so this becomes a flashcard.');
      }
    });

    test('a :: b in the diary stays a diary text', () {
      final g = parse(' Mood :: awful ', CaptureType.diary);
      expect(g.type, CaptureType.diary);
      expect(g.title, 'Mood :: awful');
      expect([g.front, g.back], [null, null]);
      expect(g.hint, isEmpty);
    });

    test('both sides must be non-empty', () {
      for (final text in ['a ::', ':: b', '::', '  ::  ']) {
        final g = parse(text);
        expect(g.type, CaptureType.note, reason: text);
        expect(g.front, null);
        expect(g.back, null);
        expect(g.title, text.trim());
      }
    });

    test('splits at the first spaced ::', () {
      final g = parse('a :: b::c');
      expect(g.front, 'a');
      expect(g.back, 'b::c');
      expect(parse('std::vector :: a list').front, 'std::vector');
    });

    test('needs a space on at least one side', () {
      for (final text in ['std::vector', 'a::b::c', 'Use std::move() here']) {
        final g = parse(text);
        expect(g.type, CaptureType.note, reason: text);
        expect(g.front, null, reason: text);
        expect(g.title, text);
      }
      for (final text in ['a:: b', 'a ::b', 'a :: b', 'a\n::b']) {
        final g = parse(text);
        expect(g.type, CaptureType.card, reason: text);
        expect([g.front, g.back], ['a', 'b'], reason: text);
      }
    });

    test('days and durations inside a card stay in it', () {
      final g = parse('tomorrow :: 45 min');
      expect(g.type, CaptureType.card);
      expect([g.due, g.minutes], everyElement(null));
      expect(g.back, '45 min');
    });
  });

  group('days', () {
    test('today, tonight and tomorrow', () {
      expect(parse('Gym today').due, today);
      expect(parse('Gym tonight').due, today);
      expect(parse('Gym TOMORROW').due, tomorrow);
      final g = parse('Gym tomorrow');
      expect(g.type, CaptureType.event);
      expect(g.start, null);
      expect(g.title, 'Gym');
      expect(g.hint, 'Looks like an event tomorrow. It goes to the calendar.');
    });

    test('a weekday is the next one, never today, across the year end', () {
      expect(parse('x Thursday').due, Day(2026, 12, 31));
      expect(parse('x friday').due, Day(2027, 1, 1));
      expect(parse('x saturday').due, Day(2027, 1, 2));
      expect(parse('x sunday').due, Day(2027, 1, 3));
      expect(parse('x Monday').due, Day(2027, 1, 4));
      expect(parse('x tuesday').due, Day(2027, 1, 5));
      expect(parse('x wednesday').due, Day(2027, 1, 6));
      expect(
        parse('x friday').hint,
        'Looks like an event Friday. It goes to the calendar.',
      );
    });

    test('only whole words', () {
      for (final text in [
        'Mondays are long',
        'sundayschool',
        'todays list',
        'émonday',
        'mondayé',
        'monday\u0301',
        'Monday\'s notes',
        'Sunday-school',
        'x_monday',
        'friday13',
      ]) {
        final g = parse(text);
        expect(g.type, CaptureType.note, reason: text);
        expect(g.title, text);
      }
    });

    test('punctuation does not hide a day', () {
      expect(parse('Call mom, tomorrow.').title, 'Call mom.');
      expect(parse('Call mom (tomorrow)').title, 'Call mom');
      expect(parse('Tomorrow: call mom').title, 'call mom');
      expect(parse('Call mom - tomorrow').title, 'Call mom');
    });

    test('the first day word wins and only it is removed', () {
      final g = parse('Move monday class to friday');
      expect(g.due, Day(2027, 1, 4));
      expect(g.title, 'Move class to friday');
    });

    test('a task gets a due date and stays a task', () {
      final g = parse('Finish problem set 4 by Friday', CaptureType.task);
      expect(g.type, CaptureType.task);
      expect(g.due, Day(2027, 1, 1));
      expect(g.start, null);
      expect(g.title, 'Finish problem set 4');
      expect(g.hint, 'Due Friday.');
    });

    test('other chosen types keep their words', () {
      for (final type in [
        CaptureType.diary,
        CaptureType.card,
        CaptureType.session,
      ]) {
        final g = parse('Today I finally understood entropy', type);
        expect(g.type, type);
        expect(g.title, 'Today I finally understood entropy');
        expect([g.due, g.start], everyElement(null));
        expect(g.hint, '');
      }
    });
  });

  group('times', () {
    test('both spellings, with the day word', () {
      for (final text in [
        'Group study tomorrow 15:00',
        'Group study tomorrow at 15h00',
        'Group study tomorrow 15H00',
        'Group study tomorrow 15:00h',
        'Group study at 15:00 tomorrow',
      ]) {
        final g = parse(text);
        expect(g.type, CaptureType.event, reason: text);
        expect(g.start, DateTime(2026, 12, 31, 15), reason: text);
        expect(g.due, tomorrow, reason: text);
        expect(g.title, 'Group study', reason: text);
        expect(g.minutes, null, reason: text);
      }
      expect(parse('x 15h30').start, DateTime(2026, 12, 30, 15, 30));
      expect(
        parse('x tomorrow 9:05').hint,
        'Looks like an event tomorrow at 09:05. It goes to the calendar.',
      );
    });

    test('a time alone that has passed means tomorrow', () {
      expect(parse('x 09:59').start, DateTime(2026, 12, 31, 9, 59));
      expect(parse('x 10:00').start, DateTime(2026, 12, 30, 10));
      expect(parse('x 0:00').start, DateTime(2026, 12, 31));
      expect(parse('x 23:59').start, DateTime(2026, 12, 30, 23, 59));
      expect(
        parseCapture(
          'x 10:00',
          chosen: CaptureType.note,
          now: DateTime(2026, 12, 31, 10, 0, 30),
        ).start,
        DateTime(2026, 12, 31, 10),
      );
      expect(
        parseCapture(
          'x 08:00',
          chosen: CaptureType.note,
          now: DateTime(2026, 12, 31, 10),
        ).start,
        DateTime(2027, 1, 1, 8),
      );
    });

    test('an explicit today stays today even when passed', () {
      expect(parse('x today 08:00').start, DateTime(2026, 12, 30, 8));
    });

    test('a task with a time is due that day and keeps the time', () {
      final g = parse('Submit at 09:00', CaptureType.task);
      expect(g.type, CaptureType.task);
      expect(g.due, tomorrow);
      expect(g.start, DateTime(2026, 12, 31, 9));
      expect(g.title, 'Submit');
      expect(g.hint, 'Due at 09:00.');
    });

    test('a chosen event is filled in', () {
      final g = parse('Dentist friday 14:00', CaptureType.event);
      expect(g.start, DateTime(2027, 1, 1, 14));
      expect(g.title, 'Dentist');
    });

    test('not times', () {
      for (final text in [
        'x 24:00',
        'x 12:60',
        'x 115:00',
        'x 15:000',
        'x 1:15:00',
        'x a15:00',
      ]) {
        expect(parse(text).start, null, reason: text);
      }
    });

    test('clock-change weeks keep the wall time and the calendar day', () {
      for (final from in [
        DateTime(2026, 3, 7, 12), // US spring forward on the 8th
        DateTime(2026, 10, 31, 12), // US fall back on 1 November
        DateTime(2018, 11, 3, 12), // Brazil skipped midnight on the 4th
        DateTime(2019, 2, 16, 12), // Brazil fell back
      ]) {
        final next = Day.of(from).addDays(1);
        final g = parseCapture('x 09:00', chosen: CaptureType.note, now: from);
        expect(g.due, next);
        expect(g.start, next.at(9));
        final w = parseCapture(
          'x tomorrow',
          chosen: CaptureType.task,
          now: from,
        );
        expect(w.due, next);
      }
    });
  });

  group('durations', () {
    test('a note becomes a study session', () {
      final g = parse('Linear algebra 45 min');
      expect(g.type, CaptureType.session);
      expect(g.minutes, 45);
      expect(g.title, 'Linear algebra');
      expect(g.hint, 'A 45-minute study session for the study log.');
    });

    test('spellings', () {
      const cases = {
        'x 45min': 45,
        'x 45 mins': 45,
        'x 45 minutes': 45,
        'x 1 minute': 1,
        'x 2 h': 120,
        'x 2h': 120,
        'x 1 hour': 60,
        'x 3 HOURS': 180,
        'x 1 h 30 min': 90,
        'x for 1h 15min': 75,
      };
      cases.forEach((text, minutes) {
        final g = parse(text, CaptureType.session);
        expect(g.minutes, minutes, reason: text);
        expect(g.title, 'x', reason: text);
      });
      expect(parse('x 2 h').hint, 'A 2-hour study session for the study log.');
    });

    test('not durations', () {
      for (final text in [
        'x 45 minimum',
        'x 2 hats',
        'x 1.5 h',
        'x a45 min',
        'x 0 min',
        'x 25 h',
        'x 99999999999999999999 min',
      ]) {
        final g = parse(text);
        expect(g.minutes, null, reason: text);
        expect(g.type, CaptureType.note, reason: text);
        expect(g.title, text);
      }
    });

    test('a task keeps its type and takes the minutes', () {
      final g = parse('Revise for 45 min tomorrow', CaptureType.task);
      expect(g.type, CaptureType.task);
      expect(g.minutes, 45);
      expect(g.due, tomorrow);
      expect(g.title, 'Revise');
      expect(parse('Revise 45 min', CaptureType.task).hint, '');
    });

    test('with a day or time, the event wins and takes the length', () {
      final g = parse('Study group tomorrow 15:00 2 h');
      expect(g.type, CaptureType.event);
      expect(g.minutes, 120);
      expect(g.title, 'Study group');
    });

    test('a chosen session keeps day words', () {
      final g = parse('Physics today 45 min', CaptureType.session);
      expect(g.title, 'Physics today');
      expect([g.due, g.start], everyElement(null));
    });

    test('diary text is left alone', () {
      final g = parse('Studied 2 h', CaptureType.diary);
      expect(g.type, CaptureType.diary);
      expect(g.minutes, null);
      expect(g.title, 'Studied 2 h');
    });
  });

  group('brackets', () {
    test('typed brackets stay', () {
      expect(parse('Revise f() tomorrow').title, 'Revise f()');
      expect(parse('[ ] buy milk tomorrow').title, '[ ] buy milk');
      expect(parse('tomorrow run main() [ ]').title, 'run main() [ ]');
    });

    test('a pair emptied by a removal goes', () {
      expect(parse('Call mom (tomorrow)').title, 'Call mom');
      expect(parse('Call mom [ at 15:00 ] please').title, 'Call mom please');
      expect(parse('Call mom (tomorrow 15:00)').title, 'Call mom');
      expect(parse('Call mom ((tomorrow))').title, 'Call mom');
      expect(parse('f() (tomorrow)').title, 'f()');
      expect(parse('(tomorrow)').title, '(tomorrow)');
    });
  });

  group('hours with minutes', () {
    test('are durations', () {
      const cases = {
        'x 1 h 30': 90,
        'x 1h 30': 90,
        'x 1h30': 90,
        'x 2H05': 125,
        'x 4h30': 270,
        'x 1 h and 30 min': 90,
        'x 1 hour and 30 minutes': 90,
        'x 1h30min': 90,
      };
      cases.forEach((text, minutes) {
        final g = parse(text, CaptureType.session);
        expect(g.minutes, minutes, reason: text);
        expect(g.start, null, reason: text);
        expect(g.title, 'x', reason: text);
      });
    });

    test('from 5h, with a leading zero or with a colon are times', () {
      const cases = {
        'x 5h30': (5, 30),
        'x 01h30': (1, 30),
        'x 1:30': (1, 30),
        'x 15h30': (15, 30),
      };
      cases.forEach((text, time) {
        final g = parse('$text tomorrow');
        expect(g.start, DateTime(2026, 12, 31, time.$1, time.$2), reason: text);
        expect(g.minutes, null, reason: text);
      });
    });

    test('a following time is not taken as minutes', () {
      for (final text in ['x 2 h 15:00', 'x 2 h 15h00', 'x 2 h 10 pm']) {
        final g = parse(text);
        expect(g.minutes, 120, reason: text);
        expect(g.start, isNotNull, reason: text);
        expect(g.title, 'x', reason: text);
      }
    });
  });

  group('am and pm', () {
    test('are read and leave the title', () {
      const cases = {
        '3:30 pm': (15, 30),
        '3:30pm': (15, 30),
        '3 pm': (15, 0),
        '3PM': (15, 0),
        '3 p.m.': (15, 0),
        '1h30 pm': (13, 30),
        '12 am': (0, 0),
        '12 pm': (12, 0),
        '12:15 am': (0, 15),
        '9 am': (9, 0),
      };
      cases.forEach((text, time) {
        final g = parse('Call tomorrow at $text');
        expect(g.start, DateTime(2026, 12, 31, time.$1, time.$2), reason: text);
        expect(g.title, 'Call', reason: text);
        expect(g.minutes, null, reason: text);
      });
    });

    test('not am or pm', () {
      for (final text in ['x 3 amigos', 'x 13 pm', 'x 0 am', 'x 1.3 pm']) {
        expect(parse(text).start, null, reason: text);
      }
    });
  });

  group('ranges', () {
    test('of times give the start and the length', () {
      for (final text in [
        'Meet 15:00-16:00',
        'Meet 15:00 – 16:00',
        'Meet from 15:00 to 16:00',
        'Meet 3 pm - 4 pm',
        'Meet 3-4 pm',
        'Meet from 3 to 4pm',
      ]) {
        final g = parse(text);
        expect(g.type, CaptureType.event, reason: text);
        expect(g.start, DateTime(2026, 12, 30, 15), reason: text);
        expect(g.minutes, 60, reason: text);
        expect(g.title, 'Meet', reason: text);
      }
      expect(parse('Meet 11-1 pm').start, DateTime(2026, 12, 30, 11));
      expect(parse('Meet 11-1 pm').minutes, 120);
    });

    test('a task and a session take the length', () {
      final t = parse('Meet tomorrow 15:00-16:30', CaptureType.task);
      expect(t.minutes, 90);
      expect(t.start, DateTime(2026, 12, 31, 15));
      final s = parse('Physics 15:00-16:00', CaptureType.session);
      expect(s.minutes, 60);
      // A session has no field for its start, so the words stay.
      expect(s.title, 'Physics 15:00-16:00');
      expect(s.start, null);
      final d = parse('Physics 15:00-16:00', CaptureType.diary);
      expect(d.title, 'Physics 15:00-16:00');
      expect(d.minutes, null);
    });

    test('an end not after the start keeps the start only', () {
      for (final text in ['Meet 15:00-14:00', 'Meet 15:00-15:00']) {
        final g = parse(text);
        expect(g.start, DateTime(2026, 12, 30, 15), reason: text);
        expect(g.minutes, null, reason: text);
        expect(g.title, 'Meet', reason: text);
      }
    });

    test('of durations take the upper end', () {
      for (final text in ['Review 5-10 min', 'Review 5–10 min']) {
        final g = parse(text);
        expect(g.minutes, 10, reason: text);
        expect(g.title, 'Review', reason: text);
      }
      expect(parse('Review 1-2 h').minutes, 120);
    });

    test('a spaced dash before a duration is not a range', () {
      final g = parse('Chapter 3 - 45 min');
      expect(g.minutes, 45);
      expect(g.title, 'Chapter 3');
    });
  });

  group('links and paths', () {
    test('words inside them are ignored', () {
      for (final text in [
        'https://x.com/today',
        'Read https://x.com/a?d=friday&t=15:00',
        '(see http://x.com/45-min)',
        'www.x.com/tomorrow',
        'x.com/today',
        'open /home/me/monday',
        'open ~/tomorrow',
        'open docs/today.md',
        r'open C:\notes\friday',
      ]) {
        final g = parse(text);
        expect(g.type, CaptureType.note, reason: text);
        expect(g.title, text);
        expect([g.due, g.start, g.minutes], everyElement(null), reason: text);
      }
    });

    test('words around them still count', () {
      final g = parse('Read https://x.com/today tomorrow');
      expect(g.due, tomorrow);
      expect(g.title, 'Read https://x.com/today');
      expect(parse('Gym today/tomorrow').due, today);
    });
  });

  test('left as before', () {
    expect(parse('chapter 3:10').start, DateTime(2026, 12, 31, 3, 10));
    expect(parse('Sunday Times').due, Day(2027, 1, 3));
    expect(parse('due in 2 h').minutes, 120);
  });

  group('titles', () {
    test('are never empty', () {
      for (final text in [
        'tomorrow',
        'at 15:00',
        '45 min',
        'next friday at 9:00',
        'tomorrow!',
      ]) {
        expect(parse(text).title, text, reason: text);
      }
    });

    test('lead words go with what they lead, only as whole words', () {
      expect(parse('Exam on next Monday').title, 'Exam');
      expect(
        parse('Read chapter 3 for 45 min at home').title,
        'Read chapter 3 at home',
      );
      expect(parse('Chat tomorrow').title, 'Chat');
      expect(parse('Format friday').title, 'Format');
      expect(parse('Lunch tomorrow with João').title, 'Lunch with João');
    });

    test('accented text is untouched', () {
      final g = parse('Revisão de cálculo às 15h30 tomorrow');
      expect(g.title, 'Revisão de cálculo às');
      expect(parse('Ação 🎉 tomorrow').title, 'Ação 🎉');
    });

    test('very long text is handled quickly and kept whole', () {
      final long = '${'palavra ' * 50000}${' ' * 50000}${'at ' * 20000}';
      final watch = Stopwatch()..start();
      expect(parse(long).title, long.trim());
      final g = parse('$long tomorrow');
      expect(g.due, tomorrow);
      expect(g.title, startsWith('palavra palavra'));
      for (final text in [
        '1-' * 50000,
        '15:00 - ' * 20000,
        '${'(' * 50000}tomorrow${')' * 50000}',
        'a/' * 50000,
        'from ' * 20000,
        '1 h and ' * 20000,
        '15:00${' ' * 100000}x',
      ]) {
        parse(text);
      }
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });
}
