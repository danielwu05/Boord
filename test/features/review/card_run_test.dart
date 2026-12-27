import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/features/review/review_page.dart';
import 'package:borrd/review/engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

void main() {
  late World world;
  late Topic topic;

  setUp(() {
    world = World();
    topic = world.topic('Entropy');
  });

  Future<void> open(WidgetTester tester) async {
    await pumpAt(tester, onPage(const ReviewPage(), args: ItemKind.card));
    await tester.pump();
  }

  testWidgets('shows the question, then the answer with real next times', (
    tester,
  ) async {
    world.card(topic, 'Q1');
    await open(tester);
    expect(find.text('Q1'), findsOneWidget);
    expect(find.text('Answer to Q1'), findsNothing);
    expect(find.text('Good'), findsNothing);
    world.clock.advance(const Duration(seconds: 4));
    await tester.choose('Show answer');
    expect(find.text('Answer to Q1'), findsOneWidget);
    // The first steps of FSRS for a new card.
    expect(find.text('1 min'), findsOneWidget);
    expect(find.text('6 min'), findsOneWidget);
    expect(find.text('10 min'), findsOneWidget);

    world.clock.advance(const Duration(seconds: 2));
    await tester.choose('Easy');
    final review = world.graded.single;
    expect((review.grade, review.kind), (4, ItemKind.card));
    expect(review.method, ReviewMethod.card);
    expect(review.answerMs, 4000);
    expect(review.confidence, isNull);
    expect(review.at, world.clock.now().toUtc());
    expect(
      world.store.history(limit: 1).single.message,
      'Reviewed a card in "Entropy": Easy',
    );
  });

  testWidgets('a double tap neither grades twice nor reveals the next card', (
    tester,
  ) async {
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final show = tester.getCenter(find.text('Show answer'));
    await tester.tapAt(show);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(show);
    await tester.pump(const Duration(milliseconds: 80));
    for (final grade in ['Again', 'Hard', 'Good', 'Easy']) {
      await tester.tap(find.text(grade));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(world.graded, isEmpty);

    final good = tester.getCenter(find.text('Good'));
    await tester.tapAt(good);
    await tester.tapAt(good);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(good);
    await tester.pump();
    expect(world.graded, hasLength(1));
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('Answer to Q2'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('a double click on Start cards does not show the answer', (
    tester,
  ) async {
    world.card(topic, 'Q1');
    for (final size in [phone, desktop]) {
      await pumpAt(tester, onPage(const ReviewPage()), size: size);
      await tester.pump();
      await tester.tap(find.text('Start cards'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Show answer'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Answer to Q1'), findsNothing);
      await tester.choose('Show answer');
      expect(find.text('Answer to Q1'), findsOneWidget);
    }
  });

  testWidgets('a second grade key does not grade a card shown before', (
    tester,
  ) async {
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester);
    await tester.choose('Show answer');
    await tester.choose('Next');
    await tester.choose('Show answer');
    await tester.choose('Previous');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('Answer to Q2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump(const Duration(milliseconds: 400));
    expect(world.graded, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump(const Duration(milliseconds: 400));
    expect(world.graded, hasLength(2));
  });

  testWidgets('a grade that cannot be saved is said, and can be tried again', (
    tester,
  ) async {
    world.card(topic, 'Q1');
    await open(tester);
    await tester.choose('Unsure');
    world.disk.failsCommits = true;
    await tester.choose('Easy');
    expectAnnounced(tester, 'This could not be saved.');
    expect(find.text('Answer to Q1'), findsOneWidget);
    world.disk.failsCommits = false;
    await tester.choose('Easy');
    expect(world.graded.single.confidence, 50);
    expect(find.textContaining('could not be saved'), findsNothing);
  });

  testWidgets('questions and answers are read out on their own', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    world.card(topic, 'Q1');
    await open(tester);
    expect(
      tester.getSemantics(find.text('Q1')),
      matchesSemantics(label: 'Q1', isLiveRegion: true),
    );
    await tester.choose('Show answer');
    expect(
      tester.getSemantics(find.text('Q1')),
      matchesSemantics(label: 'Q1', isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.text('Answer to Q1')),
      matchesSemantics(label: 'Answer to Q1', isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('keys reveal and grade', (tester) async {
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    expect(world.graded, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Answer to Q1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(world.graded, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(world.graded.single.grade, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Answer to Q2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
    await tester.pump();
    expect(world.graded.last.grade, 4);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('a button with the focus keeps Enter for itself', (tester) async {
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester);
    // Session, then Next, since Previous is disabled.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('Answer to Q2'), findsNothing);
  });

  testWidgets('a card graded Again comes back when it is due', (tester) async {
    world.card(topic, 'Q1');
    await open(tester);
    await tester.choose('Show answer');
    await tester.choose('Again');
    expect(find.text('Q1'), findsNothing);
    expect(find.text('Done for the moment'), findsOneWidget);
    expect(
      find.text('1 card comes back at 10:01. It appears here by itself.'),
      findsOneWidget,
    );
    world.clock.advance(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pump();
    expect(find.text('Q1'), findsOneWidget);
    expect(find.text('Show answer'), findsOneWidget);
    await tester.choose('Show answer');
    await tester.choose('Easy');
    expect(find.text('Cards done for today'), findsOneWidget);
    expect(world.graded, hasLength(2));
  });

  testWidgets('an earlier card keeps its grade, and can get another', (
    tester,
  ) async {
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester);
    await tester.choose('Show answer');
    await tester.choose('Easy');
    await tester.choose('Previous');
    expect(find.text('Q1'), findsOneWidget);
    expect(find.textContaining('You graded this Easy.'), findsOneWidget);
    await tester.choose('Next');
    expect(find.text('Q2'), findsOneWidget);
    expect(world.graded, hasLength(1));

    await tester.choose('Previous');
    await tester.choose('Show answer');
    await tester.choose('Again');
    expect(find.text('Q2'), findsOneWidget);
    expect([for (final r in world.graded) r.grade], [4, 1]);
  });

  testWidgets('a restart goes on with what is left', (tester) async {
    for (var i = 1; i <= 3; i++) {
      world.card(topic, 'Q$i');
    }
    await open(tester);
    await tester.choose('Show answer');
    await tester.choose('Easy');
    await open(tester);
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('Card 1 of 2'), findsOneWidget);
  });

  testWidgets('a card due tonight can be reviewed in the morning', (
    tester,
  ) async {
    final card = world.card(topic, 'Q1');
    final engine = ReviewEngine(targetRecall: 0.9);
    final sample = Review(
      id: 'sample',
      itemId: card.id,
      kind: ItemKind.card,
      grade: 4,
      at: DateTime(2026, 6, 1, 18),
      method: ReviewMethod.card,
    );
    final state = engine.stateOf(ItemKind.card, [sample], testTime)!;
    final gap = Day.of(state.due).diff(Day.of(sample.at));
    world.reviewed(card, daysAgo: gap, grade: 4);
    await open(tester);
    expect(find.text('Q1'), findsOneWidget);
  });

  testWidgets('the end tells what is next and what was postponed', (
    tester,
  ) async {
    for (var i = 1; i <= 4; i++) {
      world.reviewed(world.card(topic, 'Q$i'), daysAgo: 30);
    }
    world.settings((s) => s.copyWith(dailyCap: 1));
    await open(tester);
    expect(find.text('Card 1 of 1'), findsOneWidget);
    await tester.choose('Show answer');
    await tester.choose('Good');
    expect(find.text('Cards done for today'), findsOneWidget);
    expect(find.text('Good 1'), findsOneWidget);
    expect(
      find.text(
        '3 cards are postponed to tomorrow by your limit of 1 reviews a day.',
      ),
      findsOneWidget,
    );
    expect(find.text('Next: 1 card tomorrow.'), findsOneWidget);
  });

  testWidgets('a card deleted during its review makes way', (tester) async {
    final first = world.card(topic, 'Q1');
    world.card(topic, 'Q2');
    await open(tester);
    await tester.choose('Show answer');
    await tester.runAsync(() async {
      world.repos.commit('Deleted a card', (batch) => batch.delete(first));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('Good'), findsNothing);
  });

  testWidgets('fits everywhere', (tester) async {
    final long = world.save(
      const Topic(
        id: '',
        name:
            'Thermodynamics and statistical mechanics of irreversible '
            'processes, second part',
      ),
    );
    final tag = world.save(
      const Tag(id: '', name: 'Everything that is likely to be in the exam'),
    );
    world.card(
      long,
      'Explain why the entropy of an isolated system never decreases, and '
      'give two everyday examples of irreversible processes that show it',
      back: 'Verschränkungsentropieabschätzung ' * 6,
      tags: [tag.id],
    );
    await expectNoOverflowEverywhere(
      tester,
      (_) => onPage(const ReviewPage(), args: ItemKind.card),
    );
  });
}
