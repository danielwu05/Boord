import 'package:borrd/core/day.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';

import 'pump.dart';

/// Fills [store] with the life of a busy student up to [testTime], so that
/// pages can be looked at with something on them.
void fillStore(Store store) {
  final today = Day.of(testTime);
  String iso(DateTime time) => time.toUtc().toIso8601String();
  String at(int day, int hour, [int minute = 0]) =>
      iso(today.addDays(day).at(hour, minute));

  const topics = [
    'Thermodynamics',
    'Linear algebra',
    'French vocabulary',
    'Organic chemistry',
    'Calculus II, with the proofs that the lecture skipped',
    'Statistics',
  ];
  const habits = ['Read 20 pages', 'Stretch', 'No phone before breakfast'];
  store.commit('fill', [
    const Change.set('settings', 'settings', {
      'userName': 'Sam',
      'birthDate': '2003-04-12',
      'planningStyle': 'both',
      'diaryPreviews': true,
    }),
    for (final (i, name) in topics.indexed)
      Change.set('topic', 't$i', {
        'name': name,
        'notes': 'Key definition\n\nMain rule\n\nA worked example',
        'buildsOn': [if (i == 4) 't1', if (i == 5) 't4', if (i == 3) 't0'],
      }),
    for (final (i, name) in ['formula', 'exam', 'verbs'].indexed)
      Change.set('tag', 'g$i', {'name': name, 'colorIndex': i * 3}),
    for (var i = 0; i < 48; i++)
      Change.set('card', 'c$i', {
        'topicId': 't${i % 6}',
        'front': 'Question ${i + 1} about ${topics[i % 6]}',
        'back': 'Answer ${i + 1}',
        'tags': ['g${i % 3}'],
      }),
    for (var i = 0; i < 36; i++)
      for (var n = 0; n < 3; n++)
        Change.set('review', 'r$i-$n', {
          'itemId': 'c$i',
          'kind': 'card',
          'grade': const [3, 4, 2, 3, 1, 3, 3][(i + n) % 7],
          'at': at(-28 + n * 9 + i % 8, 8 + (i * 5 + n) % 13),
          'method': 'card',
          'confidence': const [95, 75, 50, 25][(i + n) % 4],
        }),
    for (var i = 0; i < 6; i++)
      Change.set('review', 'rt$i', {
        'itemId': 't$i',
        'kind': 'topic',
        'grade': 2 + i % 3,
        'at': at(-3 - i * 3, 17),
        'method': 'blurt',
      }),
    for (var i = 0; i < 24; i++)
      Change.set('session', 's$i', {
        'topicId': 't${i % 6}',
        'minutes': 25 + (i * 17) % 60,
        'notes': 'Chapter ${i + 1}',
        'at': at(-i, 9),
        'grade': i % 4 == 0 ? 3 : null,
      }),
    for (final (i, title) in [
      'Pass thermodynamics exam',
      'B2 French by June',
      'Read 24 books',
    ].indexed)
      Change.set('goal', 'goal$i', {
        'title': title,
        'percent': const [64, 38, 50][i],
      }),
    for (final (i, (name, days, topics)) in [
      ('Thermodynamics final', 12, ['t0', 't3', 't5']),
      ('Calculus II midterm', 26, ['t1', 't4']),
    ].indexed)
      Change.set('exam', 'x$i', {
        'name': name,
        'day': '${today.addDays(days)}',
        'topics': topics,
        'isOn': i == 0,
      }),
    for (final (i, title) in [
      'Finish problem set 4',
      'Read chapter 7',
      'Email the lab group about the shared measurements',
      'Buy a notebook',
      'Return library books',
      'Book the train home',
    ].indexed)
      Change.set('task', 'k$i', {
        'title': title,
        'due': i == 3 ? null : '${today.addDays(i * 2 - 2)}',
        'minutes': 15 * (i + 1),
        'goalId': i < 2 ? 'goal0' : null,
        'doneAt': i == 4 ? at(0, 8) : null,
      }),
    for (final (i, (title, day, hour, length)) in [
      ('Thermodynamics lab', 0, 11, 2),
      ('Coffee with Ana', 0, 15, 1),
      ('Group project meeting about the final report', 1, 10, 2),
      ('Dentist', 2, 9, 1),
      ('Seminar', 2, 14, 2),
      ('Gym with Leo', 4, 18, 1),
      ('Family dinner', 5, 19, 3),
      ('Concert', -3, 20, 2),
    ].indexed)
      Change.set('event', 'e$i', {
        'title': title,
        'start': at(day, hour),
        'end': at(day, hour + length),
        'notes': '',
        'tags': [if (i == 0) 'g1'],
      }),
    for (final (i, (name, day, hour, length, category)) in [
      ('Thermodynamics', 0, 9, 2, 'classes'),
      ('Linear algebra', 1, 11, 2, 'classes'),
      ('Thermodynamics', 2, 9, 2, 'classes'),
      ('Statistics', 3, 14, 2, 'classes'),
      ('Reviews', 0, 18, 1, 'review'),
      ('Reviews', 2, 18, 1, 'review'),
      ('Reviews', 5, 17, 1, 'review'),
      ('Library', 4, 10, 3, 'study'),
      ('Volunteering', 5, 13, 2, 'personal'),
    ].indexed)
      Change.set('block', 'b$i', {
        'name': name,
        'day': day,
        'hour': hour,
        'length': length,
        'reviews': category == 'review'
            ? 'window'
            : category == 'study'
            ? 'allowed'
            : 'none',
        'tags': ['g${hour % 3}'],
      }),
    for (final (i, name) in habits.indexed) ...[
      Change.set('habit', 'h$i', {'name': name, 'order': i}),
      for (var d = 0; d < 30; d++)
        if ((d * 7 + i * 3) % 5 != 0)
          Change.set('check', 'check:h$i:${today.addDays(-d)}', {
            'habitId': 'h$i',
            'day': '${today.addDays(-d)}',
            'done': true,
          }),
    ],
    for (var i = 0; i < 9; i++)
      Change.set('diary', 'diary:${today.addDays(-i)}', {
        'day': '${today.addDays(-i)}',
        'text': 'Went over the lab results with Ana. The second run agrees.',
        'mood': i % 5 + 1,
      }),
    for (final (day, name) in [(0, 'Push'), (2, 'Pull'), (5, 'Legs')]) ...[
      Change.set('gymDay', 'gym:$day', {
        'day': day,
        'name': name,
        'exercises': _exercises(name, 0),
      }),
      for (var week = 0; week < 5; week++)
        Change.set('gymSession', 'gs$day-$week', {
          'at': at(day - 5 - week * 7, 7),
          'name': name,
          'exercises': _exercises(name, 5 - week),
        }),
    ],
    for (final (i, title) in [
      'Introduction to Thermodynamics, with worked examples and answers',
      'Le Petit Prince',
      'Lecture notes week 4',
    ].indexed)
      Change.set('book', 'b$i', {
        'title': title,
        'author': i == 2 ? '' : 'A Writer',
        'kind': i == 1 ? 'epub' : 'pdf',
        'part': i,
        'readPercent': i * 40,
        if (i < 2) 'readAt': at(-i, 9),
      }),
    for (var i = 0; i < 3; i++)
      Change.set('highlight', 'h$i', {
        'bookId': 'b${i ~/ 2}',
        'part': i,
        'place': 40,
        'text': 'A passage worth keeping',
        'note': i == 0 ? 'Ask about this' : '',
      }),
    const Change.set('inbox', 'i0', {
      'text': 'Idea for the essay intro',
      'kind': 'note',
    }),
  ]);
}

List<Map<String, Object?>> _exercises(String day, int more) => [
  for (final (i, name) in switch (day) {
    'Push' => ['Bench press', 'Overhead press', 'Dips'],
    'Pull' => ['Deadlift', 'Row', 'Pull-ups'],
    _ => ['Squat', 'Romanian deadlift', 'Calf raise'],
  }.indexed)
    {
      'name': name,
      'sets': 3,
      'reps': 8 + i,
      'kg': i == 2 ? 0 : 40 + i * 10 + more * 2.5,
    },
];
