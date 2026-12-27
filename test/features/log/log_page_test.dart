import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/log/log_today.dart';
import 'package:borrd/features/log/session_dialog.dart';
import 'package:borrd/features/log/session_draft.dart';
import 'package:borrd/ui/ui.dart';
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

  List<StudySession> sessions() => repos.of(RecordTypes.studySession).all();
  List<Review> reviews() => repos.of(RecordTypes.review).all();
  List<Topic> topics() => repos.of(RecordTypes.topic).all();
  Topic topic(String name) => repos
      .of(RecordTypes.topic)
      .save(
        Topic(id: '', name: name),
        message: 'seed',
      );
  StudySession log(
    String topicId, {
    int minutes = 30,
    int daysAgo = 0,
    int? grade,
    String notes = '',
  }) => repos
      .of(RecordTypes.studySession)
      .save(
        StudySession(
          id: '',
          topicId: topicId,
          minutes: minutes,
          at: testTime.subtract(Duration(days: daysAgo)),
          grade: grade,
          notes: notes,
        ),
        message: 'seed',
      );

  Widget page([Topic? args]) => appPage('log', args: args);
  Finder input(String label) => find.descendant(
    of: find.widgetWithText(Field, label),
    matching: find.byType(EditableText),
  );
  Future<void> press(WidgetTester tester, String text) async {
    final button = find.text(text).last;
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('a graded session saves its topic and review in one commit', (
    tester,
  ) async {
    await pumpAt(tester, page());
    expect(find.text('No sessions yet today.'), findsOneWidget);
    await press(tester, 'Save session');
    expect(find.text('Choose a topic, or name a new one.'), findsOneWidget);

    await tester.enterText(input('Topic'), ' Optics ');
    await tester.enterText(input('Minutes'), '0');
    await press(tester, 'Save session');
    expect(find.text('Write the minutes, from 1 to 1440.'), findsOneWidget);
    expect(sessions(), isEmpty);

    await tester.enterText(input('Minutes'), '45');
    await tester.enterText(input('Notes'), 'Lenses');
    await press(tester, 'Good');
    await press(tester, 'Save session');

    final session = sessions().single;
    expect(topics().single.name, 'Optics');
    expect(session.topicId, topics().single.id);
    expect((session.minutes, session.notes, session.grade), (45, 'Lenses', 3));
    final review = reviews().single;
    expect((review.itemId, review.kind), (session.topicId, ItemKind.topic));
    expect((review.grade, review.method), (3, ReviewMethod.session));
    expect(review.at.isAtSameMomentAs(session.at), isTrue);
    expect(store.history(), hasLength(1));
    expect(store.history().single.message, 'Logged 45 min of "Optics"');
    expect(find.text('45 min'), findsNWidgets(2)); // The row and the total.
    expect(
      tester.widget<EditableText>(input('Notes')).controller.text,
      isEmpty,
    );
  });

  testWidgets('without a grade there is no review, and a known topic is used', (
    tester,
  ) async {
    final optics = topic('Optics');
    await pumpAt(tester, page());
    await tester.enterText(input('Topic'), 'opt');
    await tester.pump();
    expect(find.textContaining('as a new topic'), findsOneWidget);
    await press(tester, 'Optics');
    expect(find.textContaining('as a new topic'), findsNothing);
    await tester.enterText(input('Minutes'), '10');
    await press(tester, 'Save session');
    expect(sessions().single.topicId, optics.id);
    expect(reviews(), isEmpty);
    expect(topics(), hasLength(1));
  });

  testWidgets('starts with the topic it was opened for', (tester) async {
    await pumpAt(tester, page(topic('Optics')));
    expect(
      tester.widget<EditableText>(input('Topic')).controller.text,
      'Optics',
    );
  });

  testWidgets('keeps what is typed when the page is left', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pumpAt(
      tester,
      ValueListenableBuilder(
        valueListenable: shown,
        builder: (_, on, _) => on ? page() : const SizedBox(),
      ),
    );
    await tester.enterText(input('Notes'), 'Lenses');
    shown.value = false;
    await tester.pump();
    shown.value = true;
    await tester.pump();
    expect(find.text('Lenses'), findsOneWidget);
  });

  testWidgets('changing or deleting a session leaves its review alone', (
    tester,
  ) async {
    topic('Waves');
    await pumpAt(tester, page());
    await tester.enterText(input('Topic'), 'Optics');
    await tester.enterText(input('Minutes'), '45');
    await press(tester, 'Hard');
    await press(tester, 'Save session');
    final review = reviews().single;

    await press(tester, 'Optics');
    expect(find.textContaining('Graded Hard. That review is'), findsOneWidget);
    await tester.enterText(input('Topic').last, 'Waves');
    await tester.enterText(input('Minutes').last, '50');
    await press(tester, 'Save changes');
    expect(sessions().single.minutes, 50);
    expect(sessions().single.topicId, topics().last.id);
    expect(reviews(), [review]);

    await press(tester, 'Waves');
    await press(tester, 'Delete session');
    expect(sessions(), isEmpty);
    expect(
      find.textContaining('The review it recorded stays.'),
      findsOneWidget,
    );
    expect(reviews(), [review]);
    await press(tester, 'Undo');
    expect(sessions().single.minutes, 50);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('grading an earlier session records one review, now', (
    tester,
  ) async {
    log(topic('Optics').id, daysAgo: 3);
    await pumpAt(tester, page());
    expect(find.text('Wed 23 Dec'), findsOneWidget);
    await press(tester, 'Wed 23 Dec');
    await press(tester, 'Easy');
    await press(tester, 'Save changes');
    expect(sessions().single.grade, 4);
    expect(reviews().single.at.isAtSameMomentAs(testTime), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('asks before changes in the dialog are lost', (tester) async {
    log(topic('Optics').id);
    await pumpAt(tester, page());
    await press(tester, 'Optics');
    await tester.enterText(input('Notes').last, 'Mirrors');
    await press(tester, 'Close');
    expect(find.text('Discard your changes?'), findsOneWidget);
    await press(tester, 'Cancel');
    expect(find.text('Mirrors'), findsOneWidget);
    await press(tester, 'Save changes');
    expect(sessions().single.notes, 'Mirrors');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a session of a deleted topic can be changed', (tester) async {
    log('gone');
    await pumpAt(tester, page());
    await press(tester, 'Deleted topic');
    await tester.enterText(input('Minutes').last, '5');
    await press(tester, 'Save changes');
    expect(sessions().single.minutes, 5);
    expect(sessions().single.topicId, 'gone');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('conflicting notes are shown together and settled', (
    tester,
  ) async {
    final session = log(topic('Optics').id);
    final other = Store.memory(clock: clock, device: 'b');
    addTearDown(other.close);
    sync(store, other);
    for (final (on, text) in [(store, 'Mine'), (other, 'Theirs')]) {
      on.commit('edit', [
        Change.set('session', session.id, {'notes': text}),
      ]);
    }
    sync(store, other);
    expect(store.conflicts(), hasLength(1));

    await pumpAt(tester, page());
    await press(tester, 'Optics');
    final text = tester.widget<EditableText>(input('Notes').last).controller;
    expect(text.text, allOf(contains('Mine'), contains('Theirs')));
    text.text = 'Joined';
    await press(tester, 'Save changes');
    expect(sessions().single.notes, 'Joined');
    expect(store.conflicts(), isEmpty);

    // The next change starts from the chosen text.
    await press(tester, 'Optics');
    await tester.enterText(input('Notes').last, 'Joined again');
    await press(tester, 'Save changes');
    expect(sessions().single.notes, 'Joined again');
    expect(store.conflicts(), isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  String typed(WidgetTester tester, String label) =>
      tester.widget<EditableText>(input(label).last).controller.text;
  void rename(Topic topic, String name) => repos
      .of(RecordTypes.topic)
      .save(topic.copyWith(name: name), message: 'elsewhere');
  void remove(Topic topic) =>
      repos.of(RecordTypes.topic).delete(topic.id, message: 'elsewhere');

  for (final deleted in [false, true]) {
    final what = deleted ? 'deleted' : 'renamed';

    testWidgets('a topic $what while a new session is typed is kept', (
      tester,
    ) async {
      final optics = topic('Optics');
      await pumpAt(tester, page(optics));
      await tester.enterText(input('Minutes'), '10');
      deleted ? remove(optics) : rename(optics, 'Light');
      await tester.pumpAndSettle();
      expect(typed(tester, 'Topic'), deleted ? 'Optics' : 'Light');
      expect(find.textContaining('as a new topic'), findsNothing);
      expect(
        find.textContaining('This topic was deleted'),
        deleted ? findsOneWidget : findsNothing,
      );
      expect(find.text('Not graded'), deleted ? findsNothing : findsOneWidget);
      await press(tester, 'Save session');
      expect(sessions().single.topicId, optics.id);
      expect(topics(), hasLength(deleted ? 0 : 1));
    });

    testWidgets('a topic $what while its session is edited is kept', (
      tester,
    ) async {
      final optics = topic('Optics');
      log(optics.id);
      await pumpAt(tester, page());
      await press(tester, 'Optics');
      deleted ? remove(optics) : rename(optics, 'Light');
      await tester.pumpAndSettle();
      expect(typed(tester, 'Topic'), deleted ? 'Optics' : 'Light');
      // Nothing was typed, so closing asks nothing.
      await press(tester, 'Close');
      expect(find.text('Discard your changes?'), findsNothing);
      await press(tester, deleted ? 'Deleted topic' : 'Light');
      await tester.enterText(input('Minutes').last, '5');
      await press(tester, 'Save changes');
      expect(sessions().single.topicId, optics.id);
      expect(topics(), hasLength(deleted ? 0 : 1));
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a name typed in full stays with its topic through a rename', (
    tester,
  ) async {
    final optics = topic('Optics');
    await pumpAt(tester, page());
    await tester.enterText(input('Topic'), 'optics');
    await tester.pump();
    expect(typed(tester, 'Topic'), 'optics'); // Not rewritten while typing.
    await tester.enterText(input('Minutes'), '10');
    rename(optics, 'Light');
    await tester.pumpAndSettle();
    expect(typed(tester, 'Topic'), 'Light');
    await press(tester, 'Save session');
    expect(sessions().single.topicId, optics.id);
    expect(topics(), hasLength(1));
  });

  testWidgets('typing on past a topic name makes a new topic', (tester) async {
    final optics = topic('Optics');
    await pumpAt(tester, page());
    await tester.enterText(input('Topic'), 'Optics');
    await tester.pump();
    await tester.enterText(input('Topic'), 'Optics lab');
    await tester.enterText(input('Minutes'), '10');
    await press(tester, 'Save session');
    expect(topics(), hasLength(2));
    expect(sessions().single.topicId, isNot(optics.id));
  });

  testWidgets('a grade is not recorded for a topic that is gone', (
    tester,
  ) async {
    log('gone');
    await pumpAt(tester, page());
    await press(tester, 'Deleted topic');
    expect(find.text('Not graded'), findsOneWidget); // The new session only.
    await press(tester, 'Close');

    final optics = topic('Optics');
    await tester.enterText(input('Topic'), 'Opt');
    await tester.pump();
    await press(tester, 'Optics');
    await tester.enterText(input('Minutes'), '5');
    await press(tester, 'Good');
    remove(optics);
    await tester.pumpAndSettle();
    await press(tester, 'Save session');
    expect(reviews(), isEmpty);
    expect(sessions().map((s) => s.grade), [null, null]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('saving a session deleted elsewhere does not bring it back', (
    tester,
  ) async {
    final session = log(topic('Optics').id);
    await pumpAt(tester, page());
    await press(tester, 'Optics');
    await tester.enterText(input('Notes').last, 'Mirrors');
    repos.of(RecordTypes.studySession).delete(session.id, message: 'elsewhere');
    await press(tester, 'Save changes');
    expect(sessions(), isEmpty);
    expect(find.textContaining('This session was deleted'), findsOneWidget);
    expect(find.text('Mirrors'), findsOneWidget);
  });

  testWidgets('a session with two versions of its notes is marked', (
    tester,
  ) async {
    final session = log(topic('Optics').id);
    final other = Store.memory(clock: clock, device: 'b');
    addTearDown(other.close);
    sync(store, other);
    for (final (on, text) in [(store, 'Mine'), (other, 'Theirs')]) {
      on.commit('edit', [
        Change.set('session', session.id, {'notes': text}),
      ]);
    }
    await pumpAt(tester, page());
    expect(find.textContaining('several devices'), findsNothing);
    sync(store, other);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Notes changed on several devices'),
      findsOneWidget,
    );
  });

  testWidgets('midnight passes with the page open', (tester) async {
    final late = FakeClock(testTime);
    log(topic('Optics').id);
    await pumpAt(tester, page(), clock: late);
    expect(find.text('Earlier'), findsNothing);
    late.advance(const Duration(hours: 14, minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.text('No sessions yet today.'), findsOneWidget);
  });

  testWidgets('today shows the time, the sessions and the streak', (
    tester,
  ) async {
    await pumpAt(tester, const StudyToday());
    expect(find.text('0m'), findsOneWidget);
    log('t', minutes: 45);
    log('t', minutes: 30);
    log('t', daysAgo: 1);
    log('t', daysAgo: 3);
    await pumpAt(tester, const StudyToday());
    expect(find.text('1h 15m'), findsOneWidget);
    expect(find.text('2 sessions'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('everything fits, empty and full', (tester) async {
    Widget today() => const SingleChildScrollView(child: StudyToday());
    await expectNoOverflowEverywhere(tester, (_) => page());
    await expectNoOverflowEverywhere(tester, (_) => today());
    final long = topic(_long);
    topic('$_long too');
    for (var i = 0; i < 14; i++) {
      log(long.id, minutes: 1440, daysAgo: i ~/ 3, grade: 3, notes: _long);
    }
    final draft = SessionDraft.of(sessions().first, long);
    addTearDown(draft.dispose);
    await expectNoOverflowEverywhere(tester, (_) => page());
    await expectNoOverflowEverywhere(tester, (_) => page(long));
    await expectNoOverflowEverywhere(tester, (_) => today());
    await expectNoOverflowEverywhere(
      tester,
      (_) => SingleChildScrollView(child: SessionEditor(draft)),
    );
  });

  test('the draft is new for each app start', () {
    final container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    expect(container.read(sessionDraftProvider).isChanged, isFalse);
  });
}
