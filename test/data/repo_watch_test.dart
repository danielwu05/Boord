import 'dart:io';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final clock = FakeClock(DateTime.utc(2026, 12, 26, 12));

  group('a watcher that throws', () {
    late Store store;
    late Repos repos;
    late List<Object> reported;
    late void Function(FlutterErrorDetails)? before;

    setUp(() {
      store = Store.memory(clock: clock, device: 'a');
      repos = Repos(store, clock: clock);
      reported = [];
      before = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
    });
    tearDown(() {
      FlutterError.onError = before;
      repos.dispose();
      store.close();
    });

    test('does not fail the save or the others, and reads all again', () async {
      final broken = <Set<String>?>[];
      final fine = <Set<String>?>[];
      final goals = <Set<String>?>[];
      repos.watch('task', (ids) {
        broken.add(ids);
        if (ids != null) throw StateError('broken');
      });
      repos.watch('task', fine.add);
      repos.watch('goal', goals.add);

      final task = repos.commit('m', (batch) {
        batch.save(const Goal(id: 'g', title: 'g'));
        return batch.save(const Task(id: 't', title: 't'));
      });
      expect(repos.of(RecordTypes.task).all(), [task]);
      expect(fine, [
        {'t'},
      ]);
      expect(goals, [
        {'g'},
      ]);
      expect(reported.single, isStateError);

      await pumpEventQueue();
      expect(broken, [
        {'t'},
        null,
      ]);
      expect(fine, hasLength(1));
      expect(goals, hasLength(1));
    });

    test('is told again only once when it keeps throwing', () async {
      var calls = 0;
      repos.watch('task', (_) {
        calls++;
        throw StateError('broken');
      });
      repos
          .of(RecordTypes.task)
          .save(
            const Task(id: 't', title: 't'),
            message: 'm',
          );
      await pumpEventQueue();
      expect((calls, reported.length), (2, 2));
    });

    test('reads all again next time when it failed twice', () async {
      final calls = <Set<String>?>[];
      var broken = true;
      repos.watch('task', (ids) {
        if (broken) throw StateError('broken');
        calls.add(ids);
      });
      void save(String id) => repos
          .of(RecordTypes.task)
          .save(
            Task(id: id, title: id),
            message: 'm',
          );
      save('a');
      await pumpEventQueue();
      broken = false;
      save('b');
      save('c');
      await pumpEventQueue();
      expect(calls, [
        null,
        {'c'},
      ]);
    });

    test('is not told again once it has stopped', () async {
      var calls = 0;
      final stop = repos.watch('task', (_) {
        calls++;
        throw StateError('broken');
      });
      repos
          .of(RecordTypes.task)
          .save(
            const Task(id: 't', title: 't'),
            message: 'm',
          );
      stop();
      await pumpEventQueue();
      expect(calls, 1);
    });

    test('does not stop the news of writes made elsewhere', () async {
      final fine = <Set<String>?>[];
      repos.watch('task', (_) => throw StateError('broken'));
      repos.watch('task', fine.add);
      store.commit('sync', [
        const Change.set('task', 'x', {'title': 'x'}),
      ]);
      await pumpEventQueue();
      expect(fine, [null]);
      expect(reported, isNotEmpty);
    });
  });

  test('a write that fails halfway throws and changes nothing', () async {
    final folder = Directory.systemTemp.createTempSync('borrd');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/borrd.db';
    final store = Store.open(path, clock: clock);
    addTearDown(store.close);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);
    final repo = container.read(taskRepoProvider);
    final task = repo.save(
      const Task(id: '', title: 'a'),
      message: 'm',
    );
    var changes = 0;
    container.listen(tasksProvider, (_, _) => changes++);

    final other = sqlite3.open(path);
    addTearDown(other.close);
    other.execute(
      'CREATE TRIGGER fail BEFORE INSERT ON records '
      "BEGIN SELECT RAISE(ABORT, 'broken'); END",
    );
    expect(
      () => repo.save(
        task.copyWith(title: 'b'),
        base: task,
        message: 'm',
      ),
      throwsA(isA<SqliteException>()),
    );
    await pumpEventQueue();
    expect(container.read(tasksProvider), [task]);
    expect(repo.all(), [task]);
    expect(store.history(), hasLength(1));
    expect(changes, 0);

    // The same edit can be saved again, and later news still arrives.
    other.execute('DROP TRIGGER fail');
    final edited = task.copyWith(title: 'b');
    repo.save(edited, base: task, message: 'm');
    expect(container.read(tasksProvider), [edited]);
    store.commit('sync', [
      Change.set('task', task.id, const {'title': 'c'}),
    ]);
    await pumpEventQueue();
    expect(container.read(tasksProvider).single.title, 'c');
  });

  group('saving while the widget tree is being built', () {
    late Store store;
    setUp(() => store = Store.memory(clock: clock, device: 'a'));
    tearDown(() => store.close());

    Widget app(Widget child) => ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Consumer(
              builder: (_, ref, _) => Text(
                'tasks: ${ref.watch(tasksProvider).map((t) => t.title)} '
                'goals: ${ref.watch(goalsProvider).length}',
              ),
            ),
            child,
          ],
        ),
      ),
    );

    testWidgets('from initState', (tester) async {
      // In the very first build, which is not part of a frame.
      await tester.pumpWidget(app(const _Saver({_Place.initState})));
      await tester.pump();
      expect(find.text('tasks: (initState) goals: 1'), findsOneWidget);

      // And in a later frame.
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pumpWidget(app(const _Saver({_Place.initState})));
      await tester.pump();
      expect(
        find.text('tasks: (initState, initState) goals: 2'),
        findsOneWidget,
      );
    });

    for (final place in [_Place.deactivate, _Place.dispose]) {
      testWidgets('from ${place.name}', (tester) async {
        await tester.pumpWidget(app(_Saver({place})));
        await tester.pumpWidget(app(const SizedBox()));
        expect(store.all('task'), hasLength(1));
        await tester.pump();
        expect(find.text('tasks: (${place.name}) goals: 1'), findsOneWidget);
      });
    }

    testWidgets('from both, together with the whole app', (tester) async {
      await tester.pumpWidget(
        app(const _Saver({_Place.deactivate, _Place.dispose})),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(store.all('task'), hasLength(2));
      expect(store.all('goal'), hasLength(2));
    });

    testWidgets('a save right after the frame shows all of them at once', (
      tester,
    ) async {
      await tester.pumpWidget(app(_Saver(const {_Place.dispose})));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Column)),
      );
      final seen = <int>[];
      container.listen(tasksProvider, (_, list) => seen.add(list.length));
      tester.binding.addPostFrameCallback((_) {
        container
            .read(taskRepoProvider)
            .save(
              const Task(id: '', title: 'after'),
              message: 'm',
            );
        expect(container.read(tasksProvider), hasLength(2));
      });
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pump();
      expect(container.read(tasksProvider), hasLength(2));
      expect(seen.last, 2);
    });

    testWidgets('from a tap, the list is up to date at once', (tester) async {
      late WidgetRef ref;
      await tester.pumpWidget(
        app(
          Consumer(
            builder: (_, r, _) {
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      ref
          .read(taskRepoProvider)
          .save(
            const Task(id: '', title: 'x'),
            message: 'm',
          );
      expect(ref.read(tasksProvider), hasLength(1));
      await tester.pump();
      expect(find.text('tasks: (x) goals: 0'), findsOneWidget);
    });
  });

  testWidgets('a diary editor can save when it closes', (tester) async {
    final store = Store.memory(clock: clock, device: 'a');
    final day = Day(2026, 12, 26);
    Widget app(Widget child) => ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
      child: child,
    );
    await tester.pumpWidget(app(_DiaryEditor(day)));
    // This arrives while the editor is open.
    store.commit('sync', [
      Change.set('diary', DiaryEntry.idFor(day), const {'mood': 4}),
    ]);
    await tester.pumpWidget(app(const SizedBox()));
    expect(store.all('diary').single.fields, {'mood': 4, 'text': 'typed'});
    await tester.pumpWidget(const SizedBox());
    store.close();
  });
}

enum _Place { initState, deactivate, dispose }

/// Saves a task and a goal in one commit from each of [places].
class _Saver extends ConsumerStatefulWidget {
  const _Saver(this.places);

  final Set<_Place> places;

  @override
  ConsumerState<_Saver> createState() => _SaverState();
}

class _SaverState extends ConsumerState<_Saver> {
  late final Repos _repos;

  void _save(_Place place) {
    if (!widget.places.contains(place)) return;
    _repos.commit('m', (batch) {
      batch.save(Task(id: '', title: place.name));
      batch.save(const Goal(id: '', title: 'g'));
    });
  }

  @override
  void initState() {
    super.initState();
    _repos = ref.read(reposProvider);
    _save(_Place.initState);
  }

  @override
  void deactivate() {
    _save(_Place.deactivate);
    super.deactivate();
  }

  @override
  void dispose() {
    _save(_Place.dispose);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// The pattern the usage guide gives for editors.
class _DiaryEditor extends ConsumerStatefulWidget {
  const _DiaryEditor(this.day);

  final Day day;

  @override
  ConsumerState<_DiaryEditor> createState() => _DiaryEditorState();
}

class _DiaryEditorState extends ConsumerState<_DiaryEditor> {
  late final Repo<DiaryEntry> _repo;
  late DiaryEntry _base;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(diaryEntryRepoProvider);
    _base =
        _repo.get(DiaryEntry.idFor(widget.day)) ?? DiaryEntry(day: widget.day);
  }

  @override
  void dispose() {
    _repo.save(
      _base.copyWith(text: 'typed'),
      base: _base,
      message: 'm',
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
