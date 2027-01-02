import 'dart:convert';

import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime.utc(2026, 12, 26, 18, 30, 5, 120);
final _day = Day(2026, 12, 26);
const _bench = Exercise(name: 'Bench press', sets: 4, reps: 8, kg: 62.5);

typedef _Read = Model Function(Record);

/// One filled-in example of every model, with its type name and reader.
final Map<String, (Model, _Read)> _models = {
  'task': (
    Task(
      id: 't1',
      title: 'Read',
      due: _day,
      goalId: 'g1',
      doneAt: _at,
      minutes: 40,
    ),
    Task.fromRecord,
  ),
  'goal': (
    const Goal(id: 'g1', title: 'B2 French', percent: 40),
    Goal.fromRecord,
  ),
  'exam': (
    Exam(
      id: 'x1',
      name: 'Final',
      day: _day,
      topics: ['t1'],
      isOn: false,
      target: 90,
      extraPass: false,
    ),
    Exam.fromRecord,
  ),
  'book': (
    Book(
      id: 'b1',
      title: 'Optics',
      author: 'A. Hale',
      kind: BookKind.pdf,
      place: const TextPlace(4, 120),
      percent: 35,
      readAt: _at,
    ),
    Book.fromRecord,
  ),
  'highlight': (
    const Highlight(
      id: 'h1',
      bookId: 'b1',
      place: TextPlace(4, 120),
      text: 'Light bends',
      note: 'Why?',
    ),
    Highlight.fromRecord,
  ),
  'mailAccount': (
    const MailAccount(
      id: 'a1',
      address: 'ana@example.com',
      user: 'ana',
      host: 'imap.example.com',
      port: 143,
      startTls: true,
    ),
    MailAccount.fromRecord,
  ),
  'mailMark': (
    const MailMark(id: 'm1', subject: 'Invoice', tags: ['g1']),
    MailMark.fromRecord,
  ),
  'feed': (
    const CalFeed(
      id: 'f1',
      name: 'Timetable',
      url: 'https://example.com/a.ics',
      isOn: false,
      tags: ['g1'],
    ),
    CalFeed.fromRecord,
  ),
  'event': (
    CalEvent(
      id: 'e1',
      title: 'Lab',
      start: _at,
      end: _at.add(const Duration(hours: 2)),
      notes: 'Bring coat',
    ),
    CalEvent.fromRecord,
  ),
  'block': (
    const ScheduleBlock(
      id: 'b1',
      name: 'Calculus',
      day: 6,
      hour: 22,
      length: 2,
      tags: ['g1'],
      reviews: BlockReviews.allowed,
    ),
    ScheduleBlock.fromRecord,
  ),
  'diary': (
    DiaryEntry(day: _day, mood: 4, text: 'Good day'),
    DiaryEntry.fromRecord,
  ),
  'habit': (const Habit(id: 'h1', name: 'Walk', order: 3), Habit.fromRecord),
  'check': (
    HabitCheck(habitId: 'h:1', day: _day, done: true),
    HabitCheck.fromRecord,
  ),
  'topic': (
    const Topic(id: 'p1', name: 'Entropy', notes: 'dS', buildsOn: ['p0', 'p2']),
    Topic.fromRecord,
  ),
  'card': (
    const Flashcard(
      id: 'c1',
      topicId: 'p1',
      front: 'a',
      back: 'b',
      tags: ['x'],
    ),
    Flashcard.fromRecord,
  ),
  'tag': (const Tag(id: 'x', name: 'Exam', color: 0xffe100), Tag.fromRecord),
  'review': (
    Review(
      id: 'r1',
      itemId: 'c1',
      kind: ItemKind.topic,
      grade: 3,
      at: _at,
      answerMs: 900,
      confidence: 70,
      method: ReviewMethod.quiz,
    ),
    Review.fromRecord,
  ),
  'session': (
    StudySession(
      id: 's1',
      topicId: 'p1',
      minutes: 45,
      notes: 'ch. 3',
      at: _at,
      grade: 2,
    ),
    StudySession.fromRecord,
  ),
  'inbox': (
    const InboxItem(id: 'i1', text: 'a :: b', kind: CaptureKind.card),
    InboxItem.fromRecord,
  ),
  'gymDay': (
    const GymDay(day: 2, name: 'Push', exercises: [_bench]),
    GymDay.fromRecord,
  ),
  'gymSession': (
    GymSession(id: 'y1', at: _at, name: 'Push', exercises: const [_bench]),
    GymSession.fromRecord,
  ),
  'layout': (
    const PageLayout(
      page: 'today',
      order: ['review', 'habits'],
      sizes: {'review': 'L'},
      hidden: ['quick'],
    ),
    PageLayout.fromRecord,
  ),
};

/// Wrong in type and in value, for any field.
const List<Object?> _junk = [
  null,
  true,
  -7,
  1e300,
  'junk',
  '+275760-09-13T00:00:00Z',
  '-271821-04-20T00:00:00Z',
  '9999-12-31',
  <Object?>[1, null, <String, Object?>{}],
  <String, Object?>{'a': 1},
];

void main() {
  for (final MapEntry(key: type, value: (model, read)) in _models.entries) {
    group(type, () {
      test('has its type name', () => expect(model.type, type));

      test('survives JSON', () {
        final json = jsonDecode(jsonEncode(model.toFields())) as Map;
        final back = read(
          Record(type: type, id: model.id, fields: json.cast()),
        );
        expect(back, model);
        expect(back.id, model.id);
        expect(back.toFields(), model.toFields());
      });

      test('reads an empty record', () {
        final back = read(Record(type: type, id: model.id, fields: const {}));
        expect(back.id, model.id);
        jsonEncode(back.toFields());
      });

      test('reads damaged and unknown fields', () {
        for (final key in model.toFields().keys) {
          for (final junk in _junk) {
            final back = read(
              Record(
                type: type,
                id: model.id,
                fields: {...model.toFields(), key: junk, 'fromTheFuture': 1},
              ),
            );
            expect(back.id, model.id, reason: '$key: $junk');
            jsonEncode(back.toFields());
          }
        }
      });
    });
  }

  test('conflict-checked text uses the agreed field names', () {
    Object? field(String type, String name) =>
        _models[type]!.$1.toFields()[name];
    expect(field('diary', 'text'), 'Good day');
    expect(field('topic', 'notes'), 'dS');
    expect(field('event', 'notes'), 'Bring coat');
    expect(field('session', 'notes'), 'ch. 3');
  });

  test('fixed ids follow their content', () {
    expect(DiaryEntry(day: _day).id, 'diary:2026-12-26');
    expect(HabitCheck(habitId: 'h', day: _day).id, 'check:h:2026-12-26');
    expect(const GymDay(day: 4).id, 'gym:4');
    expect(const PageLayout(page: 'today').id, 'layout:today');
  });

  test('days are keys and instants are UTC ISO strings', () {
    final task = Task(id: 't', title: '', due: _day, doneAt: _at.toLocal());
    expect(task.toFields()['due'], '2026-12-26');
    expect(task.toFields()['doneAt'], '2026-12-26T18:30:05.120Z');
    final back = Task.fromRecord(
      Record(type: 'task', id: 't', fields: task.toFields()),
    );
    expect(back.doneAt!.isUtc, isTrue);
    expect(back, task);
  });

  test('reads tags and blocks from before tags had any colour', () {
    Tag tag(Map<String, Object?> fields) =>
        Tag.fromRecord(Record(type: 'tag', id: 't', fields: fields));
    expect(tag({'colorIndex': 3}).color, 0xd6409f);
    expect(tag({'colorIndex': 3, 'color': '#123456'}).color, 0x123456);
    expect(tag({'color': 'blue'}).color, 0x2f7de1);
    BlockReviews reviews(Map<String, Object?> fields) =>
        ScheduleBlock.fromRecord(Record(type: 'block', id: 'b', fields: fields))
            .reviews;
    expect(reviews({'category': 'review'}), BlockReviews.window);
    expect(reviews({'category': 'study'}), BlockReviews.allowed);
    expect(reviews({'category': 'classes'}), BlockReviews.none);
    expect(
      reviews({'category': 'review', 'reviews': 'none'}),
      BlockReviews.none,
    );
  });

  test('defaults', () {
    expect(const Task(id: 't', title: '').minutes, 15);
    final event = CalEvent.fromRecord(
      Record(type: 'event', id: 'e', fields: {'start': _at.toIso8601String()}),
    );
    expect(event.end, _at.add(const Duration(hours: 1)));
    final backwards = CalEvent.fromRecord(
      Record(
        type: 'event',
        id: 'e',
        fields: {
          'start': _at.toIso8601String(),
          'end': _at.subtract(const Duration(days: 1)).toIso8601String(),
        },
      ),
    );
    expect(backwards.end, backwards.start);
  });

  test('copyWith changes, keeps and clears', () {
    final task = _models['task']!.$1 as Task;
    expect(task.copyWith(), task);
    expect(task.copyWith(title: 'Write').title, 'Write');
    final cleared = task.copyWith(due: null, goalId: null, doneAt: null);
    expect([cleared.due, cleared.goalId, cleared.doneAt], [null, null, null]);
    expect(cleared.minutes, 40);

    final diary = _models['diary']!.$1 as DiaryEntry;
    expect(diary.copyWith(text: 'x').mood, 4);
    expect(diary.copyWith(mood: null).mood, isNull);
    final session = _models['session']!.$1 as StudySession;
    expect(session.copyWith(minutes: 5).grade, 2);
    expect(session.copyWith(grade: null).grade, isNull);
    final review = _models['review']!.$1 as Review;
    expect(review.copyWith(answerMs: null).answerMs, isNull);
  });

  test('copyWith without arguments keeps every model equal', () {
    final copies = <Model>[
      for (final (model, _) in _models.values)
        switch (model) {
          Task m => m.copyWith(),
          Goal m => m.copyWith(),
          Exam m => m.copyWith(),
          CalFeed m => m.copyWith(),
          CalEvent m => m.copyWith(),
          ScheduleBlock m => m.copyWith(),
          DiaryEntry m => m.copyWith(),
          Habit m => m.copyWith(),
          HabitCheck m => m.copyWith(),
          Topic m => m.copyWith(),
          Flashcard m => m.copyWith(),
          Tag m => m.copyWith(),
          Review m => m.copyWith(),
          StudySession m => m.copyWith(),
          InboxItem m => m.copyWith(),
          GymDay m => m.copyWith(),
          GymSession m => m.copyWith(),
          PageLayout m => m.copyWith(),
          Book m => m.copyWith(),
          Highlight m => m.copyWith(),
          MailAccount m => m.copyWith(),
          MailMark m => m.copyWith(),
          _ => throw StateError('no copy for $model'),
        },
    ];
    expect(copies, [for (final (model, _) in _models.values) model]);
  });

  test('equality looks inside lists and maps', () {
    const a = Topic(id: 'p', name: 'n', buildsOn: ['x']);
    expect(a, Topic(id: 'p', name: 'n', buildsOn: ['x'].toList()));
    expect(a.hashCode, const Topic(id: 'p', name: 'other').hashCode);
    expect(a, isNot(const Topic(id: 'p', name: 'n', buildsOn: ['y'])));
    expect(a, isNot(const Topic(id: 'q', name: 'n', buildsOn: ['x'])));
  });

  test('confidence is optional and stays between 0 and 100', () {
    Object? read(Object? value) => Review.fromRecord(
      Record(type: 'review', id: 'r', fields: {'confidence': value}),
    ).confidence;
    expect([read(null), read('x'), read(140), read(-3)], [null, null, 100, 0]);
    final review = _models['review']!.$1 as Review;
    expect(review.copyWith(grade: 1).confidence, 70);
    expect(review.copyWith(confidence: null).confidence, isNull);
  });

  test('years outside 1900 to 2200 are unreadable', () {
    Task read(String due, String doneAt) => Task.fromRecord(
      Record(type: 'task', id: 't', fields: {'due': due, 'doneAt': doneAt}),
    );
    for (final (due, doneAt) in [
      ('1899-12-31', '1899-12-31T23:59:59Z'),
      ('2201-01-01', '2201-01-01T00:00:00Z'),
      ('9999-12-31', '+275760-09-13T00:00:00Z'),
    ]) {
      expect(read(due, doneAt).due, isNull, reason: due);
      expect(read(due, doneAt).doneAt, isNull, reason: doneAt);
    }
    expect(read('1900-01-01', '1900-01-01T00:00:00Z').due, isNotNull);
    expect(read('2200-12-31', '2200-12-31T00:00:00Z').doneAt, isNotNull);
  });

  test('a damaged fixed id is kept, also by copyWith', () {
    for (final (type, id) in [
      ('gymDay', 'gym:9'),
      ('gymDay', 'gym:'),
      ('gymDay', 'gym:03'),
      ('diary', 'diary:bad'),
      ('diary', 'x'),
      ('check', 'check:h:bad'),
      ('check', 'check:'),
      ('check', 'check:2026-01-01'),
      ('layout', 'today'),
    ]) {
      final (model, read) = _models[type]!;
      final back = read(Record(type: type, id: id, fields: model.toFields()));
      expect(back.id, id);
      final copy = switch (back) {
        GymDay m => m.copyWith(name: 'x'),
        DiaryEntry m => m.copyWith(text: 'x'),
        HabitCheck m => m.copyWith(done: false),
        PageLayout m => m.copyWith(hidden: ['x']),
        _ => throw StateError(type),
      };
      expect(copy.id, id);
    }
  });
}
