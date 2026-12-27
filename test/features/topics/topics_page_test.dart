import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/topics/held_notes.dart';
import 'package:borrd/features/topics/prerequisites.dart';
import 'package:borrd/features/topics/topic_dialogs.dart';
import 'package:borrd/features/topics/topics_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../data/store_helpers.dart' show sync;
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

const _long =
    'The thermodynamics of irreversible processes in open systems far away '
    'from their equilibrium';

void main() {
  late Store store;
  late Repos repos;
  final clock = FakeClock(testTime);

  setUp(() {
    store = Store.memory(clock: clock, device: 'a');
    repos = Repos(store, clock: clock);
    useStore(store, clock: clock);
    addTearDown(store.close);
    addTearDown(repos.dispose);
  });

  List<Topic> topics() => repos.of(RecordTypes.topic).all();
  Topic get(Topic topic) => repos.of(RecordTypes.topic).get(topic.id)!;
  Topic topic(
    String name, {
    String notes = '',
    List<String> buildsOn = const [],
  }) => repos
      .of(RecordTypes.topic)
      .save(
        Topic(id: '', name: name, notes: notes, buildsOn: buildsOn),
        message: 'seed',
      );
  Flashcard card(Topic topic, [String front = 'Front']) => repos
      .of(RecordTypes.flashcard)
      .save(
        Flashcard(id: '', topicId: topic.id, front: front, back: 'b'),
        message: 'seed',
      );
  void review(String id, ItemKind kind) => repos
      .of(RecordTypes.review)
      .save(
        Review(
          id: '',
          itemId: id,
          kind: kind,
          grade: 3,
          at: testTime,
          method: ReviewMethod.rate,
        ),
        message: 'seed',
      );

  Widget page([Topic? args]) => appPage('topics', args: args);
  final input = find.byType(EditableText);
  Future<void> press(WidgetTester tester, String text) async {
    final button = find.text(text).last;
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  /// A page that can be left, as by the navigation.
  Future<VoidCallback> pumpLeavable(WidgetTester tester, Topic open) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pumpAt(
      tester,
      ValueListenableBuilder(
        valueListenable: shown,
        builder: (_, on, _) => on ? page(open) : const SizedBox(),
      ),
    );
    return () => shown.value = false;
  }

  /// Another device that changed the notes from the same start as this one.
  void editElsewhere(Topic topic, String notes, {String? here}) {
    final other = Store.memory(clock: clock, device: 'b');
    sync(store, other);
    if (here != null) {
      store.commit('here', [
        Change.set('topic', topic.id, {'notes': here}),
      ]);
    }
    other.commit('there', [
      Change.set('topic', topic.id, {'notes': notes}),
    ]);
    sync(store, other);
    other.close();
  }

  testWidgets('lists topics with mastery and card counts', (tester) async {
    await pumpAt(tester, page());
    expect(
      find.text(
        'No topics yet. They appear when you log a session or add cards.',
      ),
      findsOneWidget,
    );
    final a = topic('Optics');
    topic('Waves');
    review(card(a).id, ItemKind.card);
    await pumpAt(tester, page());
    expect(find.text('2 tracked · average recall 100%'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Not reviewed'), findsOneWidget);
    expect(find.text('1 card'), findsOneWidget);
    expect(find.text('0 cards'), findsOneWidget);
  });

  testWidgets('finds a topic in a long list', (tester) async {
    for (var i = 10; i < 45; i++) {
      topic('Topic $i');
    }
    await pumpAt(tester, page());
    expect(find.text('Topic 44'), findsNothing);
    await press(tester, 'Show more');
    expect(find.text('Topic 44'), findsOneWidget);
    await tester.enterText(input, 'topic 31');
    await tester.pump();
    expect(find.text('Topic 31'), findsOneWidget);
    expect(find.text('Topic 44'), findsNothing);
  });

  testWidgets('refuses an empty and a second equal name', (tester) async {
    topic('Optics');
    await pumpAt(tester, page());
    await press(tester, 'Topic');
    await press(tester, 'Add topic');
    expect(find.text('Write a name.'), findsOneWidget);
    await tester.enterText(input, 'optics ');
    await press(tester, 'Add topic');
    expect(find.text('You already have a topic "optics".'), findsOneWidget);
    await tester.enterText(input, 'Waves');
    await press(tester, 'Add topic');
    expect([for (final t in topics()) t.name], ['Optics', 'Waves']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('renames an open topic', (tester) async {
    final a = topic('Optics', notes: 'n');
    await pumpAt(tester, page(a));
    await press(tester, 'Rename');
    await tester.enterText(input.last, 'Light');
    await press(tester, 'Save');
    expect(get(a).name, 'Light');
    expect(get(a).notes, 'n');
    expect(find.text('Light'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('deleting says how many cards go too', (tester) async {
    final a = topic('Optics'), b = topic('Waves', buildsOn: [a.id]);
    card(a);
    card(a);
    card(b);
    await pumpAt(tester, page(a));
    await press(tester, 'Delete');
    expect(
      find.text(
        'Its 2 cards are deleted with it. '
        'Its study sessions and past reviews stay.',
      ),
      findsOneWidget,
    );
    await press(tester, 'Cancel');
    expect(topics(), hasLength(2));
    await press(tester, 'Delete');
    await press(tester, 'Delete');
    expect(topics(), [b]);
    expect(repos.of(RecordTypes.flashcard).all().single.topicId, b.id);
    expect(
      store.history().first.message,
      'Deleted the topic "Optics" and its 2 cards',
    );
    // The deleted prerequisite is not shown, and nothing breaks.
    await press(tester, 'Waves');
    expect(find.textContaining('Nothing yet.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('undo restores a topic and its cards in one commit', (
    tester,
  ) async {
    final a = topic('Optics', notes: 'n');
    card(a);
    card(a);
    await pumpAt(tester, page(a));
    await press(tester, 'Delete');
    repos
        .of(RecordTypes.topic)
        .save(a.copyWith(name: 'Light'), message: 'elsewhere');
    await press(tester, 'Delete');
    expect(topics(), isEmpty);
    final before = store.history().length;
    await press(tester, 'Undo');
    expect((topics().single.name, topics().single.notes), ('Light', 'n'));
    expect(repos.of(RecordTypes.flashcard).all(), hasLength(2));
    expect(store.history(), hasLength(before + 1));
  });

  testWidgets('a topic without cards comes back with undo and its last notes', (
    tester,
  ) async {
    final a = topic('Optics');
    await pumpAt(tester, page(a));
    await tester.enterText(input, 'typed just now');
    await press(tester, 'Delete');
    await tester.pump(const Duration(seconds: 2));
    expect(topics(), isEmpty);
    await press(tester, 'Undo');
    expect(topics().single.notes, 'typed just now');
  });

  group('notes', () {
    testWidgets('save after a pause, in one commit', (tester) async {
      final a = topic('Optics');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'Len');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(input, 'Lenses');
      expect(get(a).notes, '');
      await tester.pump(const Duration(seconds: 1));
      expect(get(a).notes, 'Lenses');
      expect(store.history().first.message, 'Edited the notes of "Optics"');
      expect(store.history(), hasLength(2));
    });

    testWidgets('are not lost when the page is left', (tester) async {
      final a = topic('Optics');
      final leave = await pumpLeavable(tester, a);
      await tester.enterText(input, 'Lenses');
      leave();
      await tester.pump();
      expect(get(a).notes, 'Lenses');
    });

    testWidgets('are saved when the app is left', (tester) async {
      final a = topic('Optics');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'Lenses');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(get(a).notes, 'Lenses');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('stay on screen when saving fails', (tester) async {
      final a = topic('Optics');
      final broken = Store.memory(clock: clock, device: 'c');
      sync(store, broken);
      await pumpAt(tester, page(a), store: broken);
      await tester.enterText(input, 'Lenses');
      broken.close();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('Lenses'), findsOneWidget);
      expect(find.textContaining('not saved yet'), findsOneWidget);
      // The last try, on leaving, fails too, and is reported.
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isStateError);
    });

    testWidgets('show text from another device while nothing is typed', (
      tester,
    ) async {
      final a = topic('Optics', notes: 'old');
      await pumpAt(tester, page(a));
      editElsewhere(a, 'newer');
      await tester.pumpAndSettle();
      expect(find.text('newer'), findsOneWidget);
    });

    testWidgets('that conflict are both shown, and one is kept', (
      tester,
    ) async {
      final a = topic('Optics', notes: 'old');
      editElsewhere(a, 'theirs', here: 'mine');
      await pumpAt(tester, page(a));
      expect(input, findsNothing);
      expect(find.text('mine'), findsOneWidget);
      expect(find.text('theirs'), findsOneWidget);
      final mine = find.ancestor(
        of: find.text('mine'),
        matching: find.byType(Column),
      );
      final keep = find.descendant(
        of: mine.first,
        matching: find.text('Keep this one'),
      );
      await tester.ensureVisible(keep);
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(store.conflicts(), isEmpty);
      expect(get(a).notes, 'mine');

      // The editor goes on from the chosen text without a new conflict.
      expect(tester.widget<EditableText>(input).controller.text, 'mine');
      await tester.enterText(input, 'mine, and more');
      await tester.pump(const Duration(seconds: 1));
      expect(get(a).notes, 'mine, and more');
      expect(store.conflicts(), isEmpty);
    });

    testWidgets('typed while others arrive become a version to choose', (
      tester,
    ) async {
      final a = topic('Optics', notes: 'old');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'typing');
      editElsewhere(a, 'theirs');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('typing'), findsOneWidget);
      expect(find.text('theirs'), findsOneWidget);
      await press(tester, 'Keep all, one after the other');
      expect(
        get(a).notes,
        allOf(contains('typing'), contains('theirs'), contains('\n\n')),
      );
      expect(store.conflicts(), isEmpty);
      await tester.enterText(input, 'done');
      await tester.pump(const Duration(seconds: 1));
      expect(get(a).notes, 'done');
      expect(store.conflicts(), isEmpty);
    });
  });

  testWidgets('saving a topic deleted elsewhere does not bring it back', (
    tester,
  ) async {
    final a = topic('Optics');
    await pumpAt(tester, page(a));
    await press(tester, 'Rename');
    await tester.enterText(input.last, 'Light');
    repos.of(RecordTypes.topic).delete(a.id, message: 'elsewhere');
    await tester.pump();
    await press(tester, 'Save');
    expect(topics(), isEmpty);
    expect(find.textContaining('This topic was deleted'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  group('notes of a topic deleted elsewhere', () {
    const kept = 'was deleted on another device. Your notes are kept.';

    void deleteElsewhere(Topic topic) {
      final other = Store.memory(clock: clock, device: 'b');
      sync(store, other);
      other.commit('there', [Change.delete('topic', topic.id)]);
      sync(store, other);
      other.close();
    }

    /// Types into [topic] and deletes it before the notes are saved.
    Future<void> lose(WidgetTester tester, Topic topic, String text) async {
      await press(tester, topic.name);
      await tester.enterText(input, text);
      deleteElsewhere(topic);
      await tester.pumpAndSettle();
    }

    testWidgets('are offered back, each of them', (tester) async {
      final a = topic('Optics', notes: 'old'), b = topic('Waves');
      await pumpAt(tester, page());
      await lose(tester, a, 'Lenses');
      await lose(tester, b, 'Ripples');
      expect(find.text('"Optics" $kept'), findsOneWidget);
      expect(find.text('"Waves" $kept'), findsOneWidget);
      expect(topics(), isEmpty);
      // It stays.
      await tester.pump(const Duration(minutes: 2));
      expect(find.text('"Optics" $kept'), findsOneWidget);

      await tester.tap(find.text('Bring back the topic').first);
      await tester.pumpAndSettle();
      expect(topics().single.notes, 'Lenses');
      expect(find.text('"Optics" $kept'), findsNothing);
      expect(store.conflicts(), isEmpty);

      await press(tester, 'Discard');
      expect(find.text('"Waves" $kept'), findsNothing);
      expect(topics(), hasLength(1));
      await press(tester, 'Undo');
      expect(find.text('"Waves" $kept'), findsOneWidget);
    });

    testWidgets('come back under the name given while typing', (tester) async {
      final a = topic('Optics'), other = topic('Waves');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'Lenses');
      repos
          .of(RecordTypes.topic)
          .save(
            a.copyWith(name: 'Light', buildsOn: [other.id]),
            message: 'elsewhere',
          );
      await tester.pump();
      deleteElsewhere(a);
      await tester.pumpAndSettle();
      await press(tester, 'Bring back the topic');
      expect(get(a).name, 'Light');
      expect(get(a).buildsOn, [other.id]);
      expect(get(a).notes, 'Lenses');
    });

    testWidgets('are saved back when the app closes', (tester) async {
      final a = topic('Optics');
      await pumpAt(tester, page());
      await lose(tester, a, 'Lenses');
      expect(topics(), isEmpty);
      await tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(topics().single.notes, 'Lenses');
      expect(find.text('"Optics" $kept'), findsNothing);
    });

    testWidgets('are kept when the pause ran out first', (tester) async {
      final a = topic('Optics');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'Lenses');
      deleteElsewhere(a);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('"Optics" $kept'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('join the topic when it returns by itself', (tester) async {
      final a = topic('Optics', notes: 'old');
      await pumpAt(tester, page());
      await lose(tester, a, 'Lenses');
      repos.of(RecordTypes.topic).save(a, message: 'elsewhere');
      await tester.pumpAndSettle();
      expect(topics().single.notes, 'Lenses');
      expect(find.text('"Optics" $kept'), findsNothing);
    });

    testWidgets('are not offered for a topic deleted here', (tester) async {
      final a = topic('Optics');
      await pumpAt(tester, page(a));
      await tester.enterText(input, 'Lenses');
      await press(tester, 'Delete');
      expect(find.textContaining(kept), findsNothing);
    });

    testWidgets('fit', (tester) async {
      final a = topic(_long);
      await pumpAt(tester, page());
      await lose(tester, a, 'Lenses');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TopicsPage)),
      );
      final held = container.read(heldNotesProvider);
      await expectNoOverflowEverywhere(
        tester,
        (_) => ProviderScope(
          overrides: [heldNotesProvider.overrideWithBuild((_, _) => held)],
          child: const SingleChildScrollView(child: HeldTopics()),
        ),
      );
    });
  });

  testWidgets('shows newer text when what was typed is erased', (tester) async {
    final a = topic('Optics', notes: 'old');
    await pumpAt(tester, page(a));
    await tester.enterText(input, 'old and');
    editElsewhere(a, 'newer');
    await tester.pump();
    await tester.enterText(input, 'old');
    await tester.pump();
    expect(tester.widget<EditableText>(input).controller.text, 'newer');
    await tester.pump(const Duration(seconds: 2));
    expect(get(a).notes, 'newer');
    expect(store.conflicts(), isEmpty);
  });

  group('prerequisites', () {
    test('never form a loop', () {
      final a = topic('A'), b = topic('B'), c = topic('C');
      setPrerequisite(repos, b.id, a, on: true);
      setPrerequisite(repos, c.id, b, on: true);
      setPrerequisite(repos, a.id, c, on: true);
      setPrerequisite(repos, a.id, a, on: true);
      expect(get(a).buildsOn, isEmpty);
      expect(get(c).buildsOn, [b.id]);
      setPrerequisite(repos, c.id, b, on: false);
      setPrerequisite(repos, a.id, c, on: true);
      expect(get(a).buildsOn, [c.id]);
    });

    test('a loop made by two devices does not hang and can be undone', () {
      final a = topic('A'), b = topic('B', buildsOn: [a.id]);
      repos
          .of(RecordTypes.topic)
          .save(a.copyWith(buildsOn: [b.id]), message: 'seed');
      expect(buildsUpon(topics(), a.id, 'other'), isFalse);
      setPrerequisite(repos, a.id, b, on: false);
      expect(get(a).buildsOn, isEmpty);
    });

    testWidgets('are ticked in a dialog and opened from the topic', (
      tester,
    ) async {
      final a = topic('Algebra');
      final b = topic('Calculus', buildsOn: [a.id]);
      final c = topic('Sets');
      await pumpAt(tester, page(a));
      await press(tester, 'Change');
      expect(find.text('It builds on this topic already'), findsOneWidget);
      await press(tester, 'Calculus');
      expect(get(a).buildsOn, isEmpty);
      await press(tester, 'Sets');
      expect(get(a).buildsOn, [c.id]);
      expect(get(b).buildsOn, [a.id]);
      await press(tester, 'Close');
      await press(tester, 'Sets');
      expect(find.textContaining('Nothing yet.'), findsOneWidget);
      await press(tester, 'Topics');
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.textContaining('Nothing yet.'), findsNothing);
    });
  });

  testWidgets('everything fits, empty and full', (tester) async {
    await expectNoOverflowEverywhere(tester, (_) => page());
    final empty = topic('Optics');
    await expectNoOverflowEverywhere(tester, (_) => page(empty));

    final full = topic(
      _long,
      notes: List.filled(5, _long).join('\n'),
      buildsOn: [for (var i = 0; i < 3; i++) topic('$_long $i').id],
    );
    for (var i = 0; i < 10; i++) {
      review(card(full, _long).id, ItemKind.card);
      repos
          .of(RecordTypes.studySession)
          .save(
            StudySession(
              id: '',
              topicId: full.id,
              minutes: 1440,
              at: testTime,
              notes: _long,
            ),
            message: 'seed',
          );
      topic('Topic $i');
    }
    await expectNoOverflowEverywhere(tester, (_) => page());
    await expectNoOverflowEverywhere(tester, (_) => page(full));
    final name = TextEditingController(text: _long);
    addTearDown(name.dispose);
    await expectNoOverflowEverywhere(
      tester,
      (_) => SingleChildScrollView(
        child: Column(
          children: [
            TopicNameForm(topic: full, name: name),
            PrerequisitePicker(topicId: full.id),
          ],
        ),
      ),
    );
    editElsewhere(full, 'theirs $_long', here: 'mine $_long');
    await expectNoOverflowEverywhere(tester, (_) => page(full));
  });
}
