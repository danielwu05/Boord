import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/markdown_export.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeClock clock;
  late Store store;
  late Repos repos;

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 26, 12));
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
    addTearDown(() {
      repos.dispose();
      store.close();
    });
  });

  T save<T extends Model>(T item) =>
      repos.commit('Saved', (batch) => batch.save(item));

  test('nothing gives no files', () async {
    expect(await exportMarkdown(store), isEmpty);
  });

  test('every kind is there, in a file that says what it is', () async {
    final day = Day(2026, 12, 26);
    save(DiaryEntry(day: day, mood: 4, text: 'A good day.'));
    final maths = save(const Topic(id: '', name: 'Maths', notes: 'Numbers.'));
    final algebra = save(
      Topic(id: '', name: 'Algebra', notes: 'Letters.', buildsOn: [maths.id]),
    );
    final tag = save(const Tag(id: '', name: 'exam'));
    save(
      Flashcard(
        id: '',
        topicId: algebra.id,
        front: 'What is x?',
        back: 'Unknown.',
        tags: [tag.id],
      ),
    );
    save(const Flashcard(id: '', topicId: 'gone', front: 'Lost?', back: 'No.'));
    final goal = save(const Goal(id: '', title: 'Pass', percent: 40));
    save(Task(id: '', title: 'Read', due: day, goalId: goal.id, minutes: 30));
    save(Task(id: '', title: 'Rest', doneAt: DateTime(2026, 12, 25, 9)));
    save(
      CalEvent(
        id: '',
        title: 'Exam',
        start: DateTime(2026, 12, 28, 9),
        end: DateTime(2026, 12, 28, 11),
        category: Category.classes,
        notes: 'Bring a pen.',
      ),
    );
    save(
      StudySession(
        id: '',
        topicId: maths.id,
        minutes: 45,
        notes: 'Went well.',
        at: DateTime(2026, 12, 24, 18),
        grade: 3,
      ),
    );
    save(StudySession(id: '', topicId: 'x', minutes: 5, at: clock.now()));
    final habit = save(const Habit(id: '', name: 'Walk'));
    save(HabitCheck(habitId: habit.id, day: day));
    save(HabitCheck(habitId: habit.id, day: day.addDays(-1), done: false));
    const press = Exercise(name: 'Press', sets: 3, reps: 8, kg: 62.5);
    save(const GymDay(day: 0, name: 'Push', exercises: [press]));
    save(
      GymSession(
        id: '',
        at: DateTime(2026, 12, 21, 7),
        name: 'Push',
        exercises: const [press],
      ),
    );
    save(
      const ScheduleBlock(id: '', name: 'Lecture', day: 1, hour: 9, length: 2),
    );
    save(const InboxItem(id: '', text: 'Call home'));

    expect(await exportMarkdown(store), {
      'Diary/2026-12-26.md':
          '# Saturday 2026-12-26\n\nMood: 4 of 5\n\nA good day.\n\n',
      'Topics/Algebra.md': '# Algebra\n\nBuilds on: Maths\n\nLetters.\n\n',
      'Topics/Maths.md': '# Maths\n\nNumbers.\n\n',
      'Flashcards/Algebra.md':
          '# Algebra\n\n## Card 1\n\nTags: exam\n\n'
          '**Front**\n\nWhat is x?\n\n**Back**\n\nUnknown.\n\n',
      'Flashcards/Cards without a topic.md':
          '# Cards without a topic\n\n## Card 1\n\n'
          '**Front**\n\nLost?\n\n**Back**\n\nNo.\n\n',
      'Tasks.md':
          '# Tasks\n\n'
          '- [ ] Read (due 2026-12-26, 30 min, goal: Pass)\n'
          '- [x] Rest (15 min, done 2026-12-25 09:00)\n',
      'Goals.md': '# Goals\n\n- Pass (40%)\n',
      'Events.md':
          '# Events\n\n## Exam\n\n'
          '2026-12-28 09:00 to 2026-12-28 11:00, Classes\n\nBring a pen.\n\n',
      'Weekly schedule.md':
          '# Weekly schedule\n\n## Tuesday\n\n'
          '- 09:00 to 11:00: Lecture (Personal)\n',
      'Study sessions.md':
          '# Study sessions\n\n'
          '## 2026-12-26 12:00: Deleted topic\n\n5 min\n\n'
          '## 2026-12-24 18:00: Maths\n\n45 min, graded Good\n\n'
          'Went well.\n\n',
      'Habits.md': '# Habits\n\n## Walk\n\nDone on:\n\n- 2026-12-26\n\n',
      'Gym program.md':
          '# Gym program\n\n## Monday: Push\n\n- Press: 3 × 8, 62.5 kg\n\n',
      'Gym log.md':
          '# Gym log\n\n## 2026-12-21 07:00: Push\n\n'
          '- Press: 3 × 8, 62.5 kg\n\n',
      'Inbox.md': '# Inbox\n\n- Call home\n',
    });
  });

  test('texts are copied exactly', () async {
    const text =
        '  # Not *mine*\r\n\n\n---\n| a | b |\n```\n<b>&amp;</b>\\\ttab  \nend ';
    save(DiaryEntry(day: Day(2026, 1, 1), text: text));
    final topic = save(const Topic(id: '', name: text, notes: text));
    save(Flashcard(id: '', topicId: topic.id, front: text, back: '$text 2'));
    save(const Task(id: '', title: text));
    save(const Goal(id: '', title: text));
    save(const Habit(id: '', name: text));
    save(const InboxItem(id: '', text: text));
    save(const ScheduleBlock(id: '', name: text, day: 0, hour: 0));
    save(
      CalEvent(
        id: '',
        title: text,
        start: clock.now(),
        end: clock.now(),
        notes: '$text 2',
      ),
    );
    save(
      StudySession(
        id: '',
        topicId: topic.id,
        minutes: 1,
        notes: '$text 2',
        at: clock.now(),
      ),
    );
    const lift = [Exercise(name: text)];
    save(const GymDay(day: 0, name: '$text 2', exercises: lift));
    save(GymSession(id: '', at: clock.now(), name: '$text 2', exercises: lift));
    final files = await exportMarkdown(store);
    expect(files, hasLength(12));
    files.forEach((path, content) {
      expect(content, contains(text), reason: path);
    });
    for (final path in ['Events', 'Study sessions', 'Gym program', 'Gym log']) {
      expect(files['$path.md'], contains('$text 2'), reason: path);
    }
    expect(
      files.entries.firstWhere((f) => f.key.startsWith('Flash')).value,
      contains('$text 2'),
    );
  });

  test('every version of a text changed on two devices is there', () async {
    final other = Store.memory(clock: clock, device: 'b');
    addTearDown(other.close);
    for (final (type, id, field) in [
      ('diary', 'diary:2026-12-26', 'text'),
      ('topic', 't', 'notes'),
      ('event', 'e', 'notes'),
      ('session', 's', 'notes'),
    ]) {
      store.commit('A', [
        Change.set(type, id, {field: 'mine $type'}),
      ]);
      other.commit('B', [
        Change.set(type, id, {field: 'theirs $type'}),
      ]);
    }
    store.applyRemote(other.commitsSince({}));
    final files = await exportMarkdown(store);
    for (final (path, type) in [
      ('Diary/2026-12-26', 'diary'),
      ('Topics/Untitled', 'topic'),
      ('Events', 'event'),
      ('Study sessions', 'session'),
    ]) {
      expect(files['$path.md'], contains('\n\nmine $type\n\n'));
      expect(files['$path.md'], contains('\n\ntheirs $type\n\n'));
      expect(files['$path.md'], contains('Version 2 of 2'));
    }
  });

  test('names are valid and different on every system', () async {
    const titles = [
      'CON', 'con.txt', 'Aux ', 'nul', 'COM1', 'lpt9.notes', 'com¹', //
      'a/b\\c:d*e?f"g<h>i|j', 'tab\tline\nbreak', '../../etc/passwd', //
      '...', '', '   ', 'end.', 'end', 'END ', '.hidden', //
      'Café', 'Cafe\u0301', 'CAFÉ', 'Cáfé', 'straße', 'STRASSE', //
      'half \ud83d pair', 'right\u202eleft', //
      'が', 'か\u3099', '한', '\u1112\u1161\u11ab',
    ];
    final long = '${'é' * 300} one', family = '👨‍👩‍👧‍👦' * 30;
    for (final title in [...titles, long, '${'é' * 300} two', family]) {
      save(Topic(id: '', name: title, notes: 'notes of <$title>'));
    }
    final files = await exportMarkdown(store);
    expect(files, hasLength(titles.length + 3));

    final reserved = RegExp(
      r'^(con|prn|aux|nul|com[0-9¹²³]|lpt[0-9¹²³])\s*(\.|$)',
      caseSensitive: false,
    );
    for (final path in files.keys) {
      final name = path.substring('Topics/'.length);
      expect(name, isNot(matches(r'[<>:"/\\|?*\u0000-\u001f\u202e]')));
      expect(name, isNot(matches(reserved)));
      expect(name, isNot(matches(r'^[. ]|[. ]\.md$')));
      expect(utf8.encode(name).length, lessThan(120));
      expect(utf8.decode(utf8.encode(name)), name);
      expect(name, isNot(contains('\u200d.')), reason: 'half an emoji');
    }
    final upper = {for (final path in files.keys) path.toUpperCase()};
    expect(upper, hasLength(files.length));

    String pathOf(String title) => files.entries
        .firstWhere((f) => f.value.contains('notes of <$title>'))
        .key;
    // These pairs are one name on a Mac.
    expect({pathOf('Café'), pathOf('Cafe\u0301')}, contains(contains('(2)')));
    expect(pathOf('か\u3099') + pathOf('が'), contains(' ('));
    expect(pathOf('\u1112\u1161\u11ab') + pathOf('한'), contains(' ('));
    // This one is not.
    expect(pathOf('Cáfé'), 'Topics/Cáfé.md');
  });

  test('spellings that a Mac may take for one name are told apart', () async {
    for (final (a, b) in [
      ('ক\u09cb', 'ক\u09c7\u09be'), // Bengali
      ('க\u0bca', 'க\u0bc6\u0bbe'), // Tamil
      ('ಕ\u0ccb', 'ಕ\u0cc6\u0cc2\u0cd5'), // Kannada
      ('ക\u0d4a', 'ക\u0d46\u0d3e'), // Malayalam
      ('\u1f82', 'α\u0313\u0300\u0345'), // Greek
      ('\u1f71', '\u03ac'),
      ('\uf900', '\u8c48'), // CJK compatibility
      ('ა', '\u1c90'), // Georgian
      ('Ꭰ', '\uab70'), // Cherokee
      ('\ua7ae', '\u026a'), // Rare Latin
      ('ẞ', 'ß'),
      ('\u212a', 'K'),
      ('\u037e', ';'),
      ('\u1fef', '`'),
    ]) {
      final other = Store.memory(clock: clock);
      for (final (id, name) in [('1', a), ('2', b)]) {
        other.commit('Saved', [
          Change.set('topic', id, {'name': name}),
        ]);
      }
      final files = await exportMarkdown(other);
      other.close();
      expect(
        files.keys.where((path) => path.contains(' (2)')),
        hasLength(1),
        reason: '$a and $b',
      );
    }
  });

  test('thousands of equal titles are numbered quickly', () async {
    for (final name in ['Notes', 'ক\u09cb', 'E\u0301tude']) {
      store.commit('Saved', [
        for (var i = 0; i < 4000; i++)
          Change.set('topic', '$name$i', {'name': name}),
      ]);
    }
    final watch = Stopwatch()..start();
    final files = await exportMarkdown(store);
    expect(files, hasLength(12000));
    expect(files, contains('Topics/Notes (4000).md'));
    // Trying every number from the start takes many times longer.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a number that a title already has is skipped', () async {
    for (final name in ['A (2)', 'A', 'a', 'A', 'A (3)']) {
      save(Topic(id: '', name: name));
    }
    final files = await exportMarkdown(store);
    expect({for (final path in files.keys) path.toLowerCase()}, hasLength(5));
  });

  test('the work is split up and reports progress', () async {
    save(DiaryEntry(day: Day(2026, 1, 1), text: 'x'));
    var turns = 0, busy = true;
    Future<void> count() async {
      while (busy) {
        await Future<void>.delayed(Duration.zero);
        turns++;
      }
    }

    final counting = count();
    final done = <double>[];
    await exportMarkdown(store, onProgress: done.add);
    busy = false;
    await counting;
    expect(done, orderedEquals([...done]..sort()));
    expect(done.last, 1);
    expect(done.length, greaterThan(8));
    expect(turns, greaterThan(8));
  });

  test('titles in other scripts are not numbered without need', () async {
    for (final name in ['数学', '物理', 'गणित', 'भौतिकी', 'Физика', 'Химия']) {
      save(Topic(id: '', name: name));
    }
    expect((await exportMarkdown(store)).keys, isNot(contains(contains('('))));
  });

  test('two entries of one day do not replace each other', () async {
    for (final (id, text) in [('diary:2026-12-26', 'one'), ('odd', 'two')]) {
      store.commit('Saved', [
        Change.set('diary', id, {'day': '2026-12-26', 'text': text}),
      ]);
    }
    final files = await exportMarkdown(store);
    expect(files, hasLength(2));
    expect(files.values.join(), allOf(contains('one'), contains('two')));
  });
}
