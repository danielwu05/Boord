import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'store_helpers.dart' show sync;

void main() {
  late FakeClock clock;
  late Store store;
  late Repos repos;

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 12, 26, 12));
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
  });
  tearDown(() {
    repos.dispose();
    store.close();
  });

  Repo<Task> tasks() => repos.of(RecordTypes.task);
  Repo<DiaryEntry> diary() => repos.of(RecordTypes.diary);
  Repo<Review> reviews() => repos.of(RecordTypes.review);

  /// The fields that the newest commit wrote.
  Set<String> written() => {
    for (final op in store.history(limit: 1).single.ops) op.field,
  };
  int commits() => store.history(limit: -1).length;

  Review newReview({String id = '', int grade = 3}) => Review(
    id: id,
    itemId: 't',
    kind: ItemKind.topic,
    grade: grade,
    at: clock.now(),
    method: ReviewMethod.rate,
  );

  group('save', () {
    test('gives a new item an id and returns it', () {
      final saved = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'Added a task',
      );
      expect(saved.id, hasLength(36));
      expect(saved.title, 'Read');
      expect(tasks().get(saved.id), saved);
      expect(store.history().single.message, 'Added a task');
    });

    test('ids sort in the order the items were made', () {
      final ids = [
        for (var i = 0; i < 50; i++)
          tasks()
              .save(
                Task(id: '', title: '$i'),
                message: 'm',
              )
              .id,
      ];
      expect([...ids]..sort(), ids);
      expect(ids.toSet(), hasLength(50));
    });

    test('commits only the fields that changed', () {
      final task = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      tasks().save(task.copyWith(minutes: 30), message: 'm');
      expect(written(), {'minutes'});
      tasks().save(
        task.copyWith(minutes: 30, due: Day(2026, 1, 2)),
        message: 'm',
      );
      expect(written(), {'due'});
      tasks().save(task.copyWith(minutes: 30), message: 'm');
      expect(written(), {'due'});
      expect(tasks().get(task.id)!.due, isNull);
    });

    test('makes no commit when nothing changed', () {
      final task = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      expect(tasks().save(task, message: 'm'), task);
      expect(commits(), 1);
    });

    test('leaves values it cannot read alone', () {
      store.commit('newer', [
        const Change.set('block', 'b', {
          'name': 'Gym',
          'reviews': 'sport',
          'day': 1,
          'hour': 7,
          'colour': 'red',
        }),
      ]);
      final blocks = repos.of(RecordTypes.scheduleBlock);
      final block = blocks.get('b')!;
      expect(block.reviews, BlockReviews.none);
      blocks.save(block, message: 'm');
      expect(commits(), 1);
      blocks.save(block.copyWith(name: 'Swim'), message: 'm');
      expect(written(), {'name'});
      expect(store.get('block', 'b')!.fields['reviews'], 'sport');
      expect(store.get('block', 'b')!.fields['colour'], 'red');
      blocks.save(block.copyWith(reviews: BlockReviews.allowed), message: 'm');
      expect(store.get('block', 'b')!.fields['reviews'], 'allowed');
    });

    test('keeps what the item shows when one field is read from another', () {
      store.commit('damaged', [
        const Change.set('event', 'e', {
          'title': 'Exam',
          'start': '2026-12-26T10:00:00.000Z',
          'end': 'later',
        }),
      ]);
      final events = repos.of(RecordTypes.calEvent);
      final event = events.get('e')!;
      final moved = event.copyWith(start: DateTime.utc(2026, 12, 26, 9));
      events.save(moved, message: 'm');
      expect(events.get('e')!.start, DateTime.utc(2026, 12, 26, 9));
      expect(events.get('e')!.end, DateTime.utc(2026, 12, 26, 11));
    });

    test('brings a deleted item back, also when it is unchanged', () {
      final task = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      tasks().delete(task.id, message: 'm');
      tasks().save(task, message: 'Undo');
      expect(tasks().all(), [task]);
    });

    test('a new item with only defaults exists', () {
      final task = tasks().save(
        const Task(id: '', title: ''),
        message: 'm',
      );
      expect(tasks().get(task.id), task);
      final day = repos.of(RecordTypes.gymDay);
      day.save(const GymDay(day: 0), message: 'm');
      expect(day.all(), [const GymDay(day: 0)]);
    });

    test('fixed ids are kept', () {
      final day = Day(2026, 12, 26);
      diary().save(
        DiaryEntry(day: day, text: 'a'),
        message: 'm',
      );
      diary().save(
        DiaryEntry(day: day, text: 'b'),
        message: 'm',
      );
      expect(diary().all().single.text, 'b');
      expect(diary().get(DiaryEntry.idFor(day))!.text, 'b');
      repos
          .of(RecordTypes.habitCheck)
          .save(
            HabitCheck(habitId: 'h', day: day),
            message: 'm',
          );
      expect(store.get('check', 'check:h:2026-12-26')!.fields['done'], true);
    });
  });

  group('two devices', () {
    late Store other;
    late Repos otherRepos;
    final day = Day(2026, 12, 26);

    setUp(() {
      other = Store.memory(clock: clock, device: 'b');
      otherRepos = Repos(other, clock: clock);
    });
    tearDown(() {
      otherRepos.dispose();
      other.close();
    });

    test('starting the same day entry apart keeps both parts', () {
      otherRepos
          .of(RecordTypes.diary)
          .save(
            DiaryEntry(day: day, text: 'Long day'),
            message: 'm',
          );
      clock.advance(const Duration(minutes: 1));
      diary().save(DiaryEntry(day: day, mood: 4), message: 'm');
      sync(store, other);
      expect(store.conflicts(), isEmpty);
      for (final r in [repos, otherRepos]) {
        final entry = r.of(RecordTypes.diary).all().single;
        expect((entry.mood, entry.text), (4, 'Long day'));
      }
    });

    test('changing the mood keeps an open text conflict; settle ends it', () {
      diary().save(
        DiaryEntry(day: day, text: 'one'),
        message: 'm',
      );
      otherRepos
          .of(RecordTypes.diary)
          .save(
            DiaryEntry(day: day, text: 'two'),
            message: 'm',
          );
      sync(store, other);
      expect(store.conflicts(), hasLength(1));
      final entry = diary().all().single;

      diary().save(entry, message: 'm');
      diary().save(entry.copyWith(mood: 2), message: 'm');
      expect(store.conflicts(), hasLength(1));

      // Choosing the text that is already shown changes nothing in the item.
      repos.commit(
        'Chose a text',
        (batch) => batch.settle(store.conflicts().single, entry.text),
      );
      expect(store.conflicts(), isEmpty);
      expect(diary().all().single, entry.copyWith(mood: 2));
    });

    test('different settings merge', () {
      final a = repos.of(RecordTypes.settings);
      final b = otherRepos.of(RecordTypes.settings);
      a.save(const Settings().copyWith(dailyCap: 50), message: 'm');
      clock.advance(const Duration(minutes: 1));
      b.save(const Settings().copyWith(userName: 'Ana'), message: 'm');
      sync(store, other);
      final merged = const Settings().copyWith(dailyCap: 50, userName: 'Ana');
      expect(a.get(Settings.recordId), merged);
      expect(b.get(Settings.recordId), merged);
    });
  });

  group('save with a base', () {
    late Store other;
    late Repos otherRepos;
    final day = Day(2026, 12, 26);

    setUp(() {
      other = Store.memory(clock: clock, device: 'b');
      otherRepos = Repos(other, clock: clock);
    });
    tearDown(() {
      otherRepos.dispose();
      other.close();
    });

    /// Saves [item] on the other device and brings it here.
    void remotely<T extends Model>(RecordType<T> type, T item) {
      sync(store, other);
      clock.advance(const Duration(minutes: 1));
      otherRepos.of(type).save(item, message: 'remote');
      sync(store, other);
    }

    group('and a text that changed meanwhile', () {
      List<Object?> texts(Store store) => [
        for (final conflict in store.conflicts())
          for (final version in conflict.versions) version.value,
      ];

      test('keeps both through autosaves until one is settled', () {
        final opened = diary().save(
          DiaryEntry(day: day, text: 'start'),
          message: 'm',
        );
        remotely(RecordTypes.diary, opened.copyWith(text: 'theirs'));
        var shown = opened;
        for (final text in ['mine', 'mine too']) {
          shown = diary().save(
            shown.copyWith(text: text),
            base: shown,
            message: 'm',
          );
        }
        shown = diary().save(
          shown.copyWith(mood: 3),
          base: shown,
          message: 'm',
        );
        sync(store, other);
        for (final s in [store, other]) {
          expect(texts(s), ['mine too', 'theirs']);
          expect(s.get('diary', opened.id)!.fields['text'], 'mine too');
        }
        repos.commit(
          'Chose a text',
          (batch) => batch.settle(store.conflicts().single, 'theirs'),
        );
        sync(store, other);
        expect(texts(store), isEmpty);
        expect(texts(other), isEmpty);
        expect(diary().get(opened.id)!.text, 'theirs');
      });

      test('keeps both when the entry is new on both devices', () {
        final opened = DiaryEntry(day: day);
        remotely(RecordTypes.diary, DiaryEntry(day: day, text: 'theirs'));
        diary().save(
          opened.copyWith(text: 'mine'),
          base: opened,
          message: 'm',
        );
        expect(texts(store), ['mine', 'theirs']);
      });

      test('has no conflict once the user typed the text shown', () {
        final opened = DiaryEntry(day: day);
        final mine = diary().save(
          opened.copyWith(text: 'their'),
          base: opened,
          message: 'm',
        );
        clock.advance(const Duration(minutes: 1));
        otherRepos
            .of(RecordTypes.diary)
            .save(
              opened.copyWith(text: 'theirs'),
              base: opened,
              message: 'm',
            );
        sync(store, other);
        expect(texts(store), ['theirs', 'their']);
        diary().save(
          mine.copyWith(text: 'theirs'),
          base: mine,
          message: 'm',
        );
        expect(texts(store), isEmpty);
      });

      test('settles only the versions that were shown', () {
        diary().save(
          DiaryEntry(day: day, text: 'one'),
          message: 'm',
        );
        otherRepos
            .of(RecordTypes.diary)
            .save(
              DiaryEntry(day: day, text: 'two'),
              message: 'm',
            );
        final third = Store.memory(clock: clock, device: 'c');
        addTearDown(third.close);
        third.commit('m', [
          Change.set('diary', DiaryEntry.idFor(day), {'text': 'three'}),
        ]);
        sync(store, other);
        final conflict = store.conflicts().single;
        sync(store, third);
        repos.commit('Chose', (batch) => batch.settle(conflict, 'one'));
        expect(texts(store), ['one', 'three']);
        final rest = store.conflicts().single;
        repos.commit('Chose', (batch) => batch.settle(rest, 'one'));
        expect(texts(store), isEmpty);
        expect(diary().all().single.text, 'one');
      });
    });

    test('keeps what changed meanwhile in other fields', () {
      final opened = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      remotely(RecordTypes.task, opened.copyWith(minutes: 45));
      final edited = opened.copyWith(title: 'Read more');
      expect(tasks().save(edited, base: opened, message: 'm'), edited);
      expect(written(), {'title'});
      expect(tasks().get(opened.id), edited.copyWith(minutes: 45));
    });

    test('lets the edit win in the same field and keeps the other value '
        'in history', () {
      final opened = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      remotely(RecordTypes.task, opened.copyWith(title: 'theirs'));
      tasks().save(
        opened.copyWith(title: 'mine'),
        base: opened,
        message: 'm',
      );
      sync(store, other);
      for (final s in [store, other]) {
        expect(s.get('task', opened.id)!.fields['title'], 'mine');
        expect(
          [
            for (final c in s.history())
              for (final op in c.ops)
                if (op.field == 'title') op.value,
          ],
          ['mine', 'theirs', 'Read'],
        );
      }
    });

    test('an editor that saves often never writes back an old value', () {
      final opened = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      var base = tasks().save(
        opened.copyWith(title: 'Read a'),
        base: opened,
        message: 'm',
      );
      remotely(RecordTypes.task, base.copyWith(minutes: 45));
      base = tasks().save(
        base.copyWith(title: 'Read ab'),
        base: base,
        message: 'm',
      );
      base = tasks().save(
        base.copyWith(title: 'Read abc'),
        base: base,
        message: 'm',
      );
      final stored = tasks().get(opened.id)!;
      expect((stored.title, stored.minutes), ('Read abc', 45));
    });

    test('an entry begun on both devices keeps both parts', () {
      final opened = DiaryEntry(day: day);
      remotely(RecordTypes.diary, DiaryEntry(day: day, text: 'theirs'));
      diary().save(opened.copyWith(mood: 4), base: opened, message: 'm');
      expect(
        diary().all().single,
        DiaryEntry(day: day, mood: 4, text: 'theirs'),
      );
    });

    test('a text replaced by the edit stays in history', () {
      final opened = DiaryEntry(day: day);
      remotely(RecordTypes.diary, DiaryEntry(day: day, text: 'theirs'));
      diary().save(
        opened.copyWith(text: 'mine'),
        base: opened,
        message: 'm',
      );
      expect(diary().all().single.text, 'mine');
      expect(
        [
          for (final c in store.history())
            for (final op in c.ops)
              if (op.field == 'text') op.value,
        ],
        ['mine', 'theirs'],
      );
    });

    test('writes nothing without an edit, also when the item is gone', () {
      final opened = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      remotely(RecordTypes.task, opened.copyWith(title: 'theirs'));
      tasks().save(opened, base: opened, message: 'm');
      expect(tasks().get(opened.id)!.title, 'theirs');
      tasks().delete(opened.id, message: 'm');
      tasks().save(opened, base: opened, message: 'm');
      expect(tasks().all(), isEmpty);
      final entry = DiaryEntry(day: day);
      diary().save(entry, base: entry, message: 'm');
      expect(diary().all(), isEmpty);
    });

    test('an edit brings a deleted item back as the editor showed it', () {
      diary().save(
        DiaryEntry(day: day, text: 'old'),
        message: 'm',
      );
      diary().delete(DiaryEntry.idFor(day), message: 'm');
      final opened = DiaryEntry(day: day);
      final edited = opened.copyWith(mood: 3);
      diary().save(edited, base: opened, message: 'm');
      expect(diary().all(), [edited]);
    });

    test('works in a batch and needs the same item', () {
      final opened = tasks().save(
        const Task(id: '', title: 'Read'),
        message: 'm',
      );
      remotely(RecordTypes.task, opened.copyWith(minutes: 45));
      repos.commit(
        'm',
        (batch) => batch.save(opened.copyWith(title: 'x'), base: opened),
      );
      expect(tasks().get(opened.id)!.minutes, 45);
      expect(
        () => tasks().save(
          opened,
          base: const Task(id: 'y', title: ''),
          message: 'm',
        ),
        throwsArgumentError,
      );
    });
  });

  group('reading', () {
    test('unknown, empty and deleted ids give null', () {
      final task = tasks().save(
        const Task(id: '', title: 'a'),
        message: 'm',
      );
      tasks().delete(task.id, message: 'm');
      expect(tasks().get(task.id), isNull);
      expect(tasks().get('nope'), isNull);
      expect(tasks().get(''), isNull);
      expect(tasks().all().byId(null), isNull);
      expect(tasks().all().byId(task.id), isNull);
      expect([task].byId(task.id), task);
    });

    test('records with a damaged id stay apart from the good ones', () {
      store.commit('damaged', [
        const Change.set('gymDay', 'gym:9', {'name': 'x'}),
        const Change.set('gymDay', 'gym:0', {'name': 'y'}),
        const Change.set('check', 'check:h', {'done': true}),
        const Change.set('diary', 'diary:someday', {'text': 'x'}),
        const Change.set('diary', 'diary:another', {'text': 'y'}),
      ]);
      final gym = repos.of(RecordTypes.gymDay);
      expect(gym.get('gym:0')!.name, 'y');
      gym.save(gym.get('gym:9')!.copyWith(name: 'z'), message: 'm');
      expect(gym.get('gym:0')!.name, 'y');
      expect(gym.get('gym:9')!.name, 'z');
      expect(repos.of(RecordTypes.habitCheck).all(), hasLength(1));
      expect(diary().all().map((e) => e.text), ['y', 'x']);
    });

    test('lists come in their documented order', () {
      List<String> order<T extends Model>(
        RecordType<T> type,
        List<T> items,
        String Function(T) label,
      ) {
        repos.commit('m', (b) => items.forEach(b.save));
        return [for (final i in repos.of(type).all()) label(i)];
      }

      final d = Day(2026, 5, 1);
      final t = DateTime.utc(2026, 5, 1, 9);
      const hour = Duration(hours: 1);
      expect(
        order(RecordTypes.task, [
          const Task(id: '1', title: 'none'),
          Task(id: '3', title: 'later', due: d.addDays(1)),
          Task(id: '4', title: 'second', due: d),
          Task(id: '2', title: 'first', due: d),
        ], (x) => x.title),
        ['first', 'second', 'later', 'none'],
      );
      expect(
        order(RecordTypes.calEvent, [
          CalEvent(id: '1', title: 'b', start: t.add(hour), end: t.add(hour)),
          CalEvent(id: '2', title: 'a', start: t, end: t.add(hour)),
        ], (x) => x.title),
        ['a', 'b'],
      );
      expect(
        order(RecordTypes.scheduleBlock, const [
          ScheduleBlock(id: '1', name: 'c', day: 1, hour: 8),
          ScheduleBlock(id: '2', name: 'b', day: 0, hour: 9),
          ScheduleBlock(id: '3', name: 'a', day: 0, hour: 8),
        ], (x) => x.name),
        ['a', 'b', 'c'],
      );
      expect(
        order(RecordTypes.diary, [
          DiaryEntry(day: d),
          DiaryEntry(day: d.addDays(1)),
        ], (x) => x.day.key),
        ['2026-05-02', '2026-05-01'],
      );
      expect(
        order(RecordTypes.habit, const [
          Habit(id: '1', name: 'c', order: 1),
          Habit(id: '3', name: 'b'),
          Habit(id: '2', name: 'a'),
        ], (x) => x.name),
        ['a', 'b', 'c'],
      );
      expect(
        order(RecordTypes.topic, const [
          Topic(id: '1', name: 'beta'),
          Topic(id: '2', name: 'Alpha'),
          Topic(id: '3', name: 'Gamma'),
        ], (x) => x.name),
        ['Alpha', 'beta', 'Gamma'],
      );
      expect(
        order(RecordTypes.review, [
          newReview(id: '2'),
          newReview(id: '1'),
          newReview(id: '3').copyWith(at: t),
        ], (x) => x.id),
        ['3', '1', '2'],
      );
      expect(
        order(RecordTypes.studySession, [
          StudySession(id: '1', topicId: '', minutes: 1, at: t),
          StudySession(id: '2', topicId: '', minutes: 1, at: t.add(hour)),
        ], (x) => x.id),
        ['2', '1'],
      );
      expect(
        order(RecordTypes.gymSession, [
          GymSession(id: '1', at: t),
          GymSession(id: '2', at: t.add(hour)),
        ], (x) => x.id),
        ['2', '1'],
      );
    });

    test('names are sorted without regard to accents or case', () {
      void sorted<T extends Model>(
        RecordType<T> type,
        T Function(String id, String name) make,
        String Function(T) name,
      ) {
        const names = [
          'Zoology',
          'Álgebra',
          'algebra II',
          'Algebra',
          'E\u0301tica', // With a separate accent.
          'Estatística',
          'Çırak',
          'Cinema',
          'Física',
          'Øre',
          'Ozone',
        ];
        repos.commit('m', (batch) {
          for (final (i, name) in names.indexed) {
            batch.save(make('$i', name));
          }
          // Equal names keep the order they were made in.
          batch.save(make('b', 'Zoology'));
        });
        final all = repos.of(type).all();
        expect(all.map(name), [
          'Algebra',
          'Álgebra',
          'algebra II',
          'Cinema',
          'Çırak',
          'Estatística',
          'E\u0301tica',
          'Física',
          'Øre',
          'Ozone',
          'Zoology',
          'Zoology',
        ]);
        expect(all.last.id, 'b');
      }

      sorted(
        RecordTypes.topic,
        (id, name) => Topic(id: id, name: name),
        (t) => t.name,
      );
      sorted(
        RecordTypes.tag,
        (id, name) => Tag(id: id, name: name),
        (t) => t.name,
      );
    });

    test('every type can be saved and read back', () {
      final at = clock.now();
      final day = Day(2026, 12, 26);
      final items = <Model>[
        const Task(id: 'x', title: 'a'),
        const Goal(id: 'x', title: 'a'),
        Exam(id: 'x', name: 'a', day: day),
        CalEvent(id: 'x', title: 'a', start: at, end: at),
        const CalFeed(id: 'x', name: 'a', url: 'https://a.b/c'),
        const ScheduleBlock(id: 'x', name: 'a', day: 1, hour: 2),
        DiaryEntry(day: day, text: 'a'),
        const Habit(id: 'x', name: 'a'),
        HabitCheck(habitId: 'x', day: day),
        const Topic(id: 'x', name: 'a'),
        const Flashcard(id: 'x', topicId: 'x', front: 'a', back: 'b'),
        const Tag(id: 'x', name: 'a'),
        newReview(id: 'x'),
        StudySession(id: 'x', topicId: 'x', minutes: 5, at: at),
        const InboxItem(id: 'x', text: 'a'),
        const GymDay(day: 2, name: 'a'),
        GymSession(id: 'x', at: at, name: 'a'),
        const Book(id: 'x', title: 'a', kind: BookKind.pdf),
        const Highlight(id: 'x', bookId: 'x', place: TextPlace(), text: 'a'),
        const MailAccount(id: 'x', address: 'a', user: 'a', host: 'a'),
        const MailMark(id: 'x', tags: ['a']),
        const PageLayout(page: 'today', order: ['a']),
        const Settings().copyWith(userName: 'a'),
      ];
      repos.commit('m', (batch) => items.forEach(batch.save));
      expect(
        {for (final i in items) i.type},
        {for (final t in RecordTypes.all) t.name},
      );
      for (final item in items) {
        final type = RecordTypes.all.singleWhere((t) => t.name == item.type);
        expect(repos.of(type).all(), [item]);
      }
      expect(commits(), 1);
    });
  });

  group('several records in one commit', () {
    test('a study session and its review', () {
      final session = repos.commit('Logged a session', (batch) {
        final session = batch.save(
          StudySession(
            id: '',
            topicId: 't',
            minutes: 25,
            at: clock.now(),
            grade: 3,
          ),
        );
        batch.save(newReview());
        return session;
      });
      expect(commits(), 1);
      expect(repos.of(RecordTypes.studySession).all(), [session]);
      expect(reviews().all().single.itemId, 't');
    });

    test('later steps see earlier ones', () {
      final task = repos.commit('m', (batch) {
        final task = batch.save(const Task(id: '', title: 'a'));
        batch.save(task.copyWith(title: 'b'));
        batch.save(task.copyWith(title: 'a'));
        return task;
      });
      expect(tasks().all(), [task]);
      repos.commit('m', (batch) {
        batch.delete(task);
        batch.save(task);
      });
      expect(tasks().all(), [task]);
      expect(commits(), 1);
    });

    test('nothing is written when a step throws', () {
      expect(
        () => repos.commit('m', (batch) {
          batch.save(const Task(id: '', title: 'a'));
          throw StateError('stop');
        }),
        throwsStateError,
      );
      expect(commits(), 0);
    });

    test('refuses asynchronous steps and late use', () {
      late Batch kept;
      expect(
        () => repos.commit('m', (batch) async {
          kept = batch;
          batch.save(const Task(id: '', title: 'a'));
        }),
        throwsArgumentError,
      );
      expect(commits(), 0);
      expect(() => kept.save(const Task(id: '', title: 'a')), throwsStateError);
    });

    test('deleting a topic with its cards leaves the rest', () {
      final topics = repos.of(RecordTypes.topic);
      final cards = repos.of(RecordTypes.flashcard);
      final topic = topics.save(
        const Topic(id: '', name: 'a'),
        message: 'm',
      );
      for (final id in [topic.id, topic.id, 'other']) {
        cards.save(
          Flashcard(id: '', topicId: id, front: 'f', back: 'b'),
          message: 'm',
        );
      }
      reviews().save(newReview(), message: 'm');
      final before = commits();
      repos.deleteTopicWithCards(topic.id, message: 'Deleted a');
      expect(commits(), before + 1);
      expect(topics.all(), isEmpty);
      expect(cards.all().map((c) => c.topicId), ['other']);
      expect(reviews().all(), hasLength(1));
    });

    test('delete removes only that record', () {
      final goals = repos.of(RecordTypes.goal);
      final goal = goals.save(
        const Goal(id: '', title: 'g'),
        message: 'm',
      );
      final task = tasks().save(
        Task(id: '', title: 'a', goalId: goal.id),
        message: 'm',
      );
      goals.delete(goal.id, message: 'm');
      goals.delete('nope', message: 'm');
      expect(commits(), 3);
      expect(tasks().all(), [task]);
      expect(goals.get(task.goalId!), isNull);
    });
  });

  group('reviews', () {
    test('are never edited or deleted', () {
      final saved = reviews().save(newReview(), message: 'm');
      expect(reviews().save(saved, message: 'm'), saved);
      expect(
        () => reviews().save(saved.copyWith(grade: 1), message: 'm'),
        throwsStateError,
      );
      expect(() => reviews().delete(saved.id, message: 'm'), throwsStateError);
      expect(
        () => repos.commit('m', (batch) => batch.delete(saved)),
        throwsStateError,
      );
      expect(
        () => repos.commit('m', (batch) {
          final review = batch.save(newReview());
          batch.save(review.copyWith(grade: 1));
        }),
        throwsStateError,
      );
      expect(commits(), 1);
      expect(reviews().all(), [saved]);
    });

    test('must have a usable grade', () {
      expect(
        () => reviews().save(newReview(grade: 0), message: 'm'),
        throwsArgumentError,
      );
      expect(commits(), 0);
    });
  });

  group('watch', () {
    test('tells the ids of its own writes at once, and only once', () async {
      final seen = <Set<String>?>[];
      repos.watch('task', seen.add);
      final task = tasks().save(
        const Task(id: '', title: 'a'),
        message: 'm',
      );
      expect(seen, [
        {task.id},
      ]);
      diary().save(DiaryEntry(day: Day(2026, 1, 1)), message: 'm');
      await pumpEventQueue();
      expect(seen, hasLength(1));
    });

    test('tells about writes made elsewhere, also among its own', () async {
      final seen = <Set<String>?>[];
      final stop = repos.watch('task', seen.add);
      store.commit('elsewhere', [
        const Change.set('task', 'x', {'title': 'x'}),
      ]);
      tasks().save(
        const Task(id: 'y', title: 'y'),
        message: 'm',
      );
      await pumpEventQueue();
      expect(seen, [
        {'y'},
        null,
      ]);
      stop();
      tasks().save(
        const Task(id: 'z', title: 'z'),
        message: 'm',
      );
      expect(seen, hasLength(2));
    });
  });
}
