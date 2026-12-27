import 'package:borrd/data/models.dart';
import 'package:borrd/features/review/review_page.dart';
import 'package:borrd/review/engine.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

const _names = ['Guessing', 'Unsure', 'Fairly sure', 'Sure'];

void main() {
  late World world;
  late Topic topic;

  setUp(() {
    world = World();
    topic = world.topic('Entropy', notes: 'It never decreases.');
  });

  Future<void> open(
    WidgetTester tester,
    Object args, {
    Size size = phone,
  }) async {
    await pumpAt(tester, onPage(const ReviewPage(), args: args), size: size);
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('cards', () {
    setUp(() {
      for (var i = 1; i <= 5; i++) {
        world.card(topic, 'Q$i');
      }
    });

    testWidgets('one tap says how sure and shows the answer', (tester) async {
      await open(tester, ItemKind.card);
      expect(find.textContaining('Or say how sure you are'), findsOneWidget);
      for (final (i, name) in _names.indexed) {
        await tester.choose(name);
        expect(find.text('Answer to Q${i + 1}'), findsOneWidget);
        expect(find.text(name), findsNothing);
        await tester.choose('Easy');
      }
      // Nothing is remembered from the card before.
      await tester.choose('Show answer');
      await tester.choose('Easy');
      expect(
        [for (final r in world.graded) r.confidence],
        [25, 50, 75, 95, null],
      );
    });

    testWidgets('keys', (tester) async {
      await open(tester, ItemKind.card, size: desktop);
      expect(find.textContaining('G, U, F or S'), findsOneWidget);
      for (final letter in [
        LogicalKeyboardKey.keyG,
        LogicalKeyboardKey.keyU,
        LogicalKeyboardKey.keyF,
        LogicalKeyboardKey.keyS,
        LogicalKeyboardKey.space,
      ]) {
        await key(tester, letter);
        expect(find.textContaining('1 to 4'), findsOneWidget);
        // Too late to say so once the answer is there.
        await key(tester, LogicalKeyboardKey.keyG);
        await key(tester, LogicalKeyboardKey.digit4);
      }
      expect(
        [for (final r in world.graded) r.confidence],
        [25, 50, 75, 95, null],
      );
    });

    testWidgets('a double tap does not grade', (tester) async {
      await open(tester, ItemKind.card);
      await tester.pump(const Duration(milliseconds: 400));
      final sure = tester.getCenter(find.text('Sure'));
      await tester.tapAt(sure);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Good'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(world.graded, isEmpty);
    });

    testWidgets('going to another card and back keeps it', (tester) async {
      await open(tester, ItemKind.card);
      await tester.choose('Unsure');
      await tester.choose('Next');
      expect(find.text('Q2'), findsOneWidget);
      expect(find.text('Unsure'), findsOneWidget);
      await tester.choose('Previous');
      // The answer was seen, so asking again would mean nothing.
      expect(find.text('Answer to Q1'), findsOneWidget);
      await tester.choose('Good');
      expect(world.graded.single.confidence, 50);
      expect(find.text('Q2'), findsOneWidget);
      // Another try at a graded card starts from the question.
      await tester.choose('Previous');
      expect(find.text('Answer to Q1'), findsNothing);
      await tester.choose('Show answer');
      await tester.choose('Good');
      expect(world.graded.last.confidence, isNull);
    });
  });

  group('topics', () {
    setUp(() => world.reviewed(topic, daysAgo: 40));

    testWidgets('writing', (tester) async {
      await open(tester, ItemKind.topic);
      await tester.enterText(find.byType(TextInput), 'Disorder');
      await tester.choose('Fairly sure');
      expect(find.text('It never decreases.'), findsOneWidget);
      await tester.choose('Good');
      expect(world.graded.single.confidence, 75);
    });

    testWidgets('writing without saying so', (tester) async {
      await open(tester, ItemKind.topic);
      await tester.choose('Compare with my notes');
      await tester.choose('Good');
      expect(world.graded.single.confidence, isNull);
    });

    testWidgets('a compared text is kept with it over a restart', (
      tester,
    ) async {
      await open(tester, ItemKind.topic);
      await tester.enterText(find.byType(TextInput), 'Disorder');
      world.clock.advance(const Duration(minutes: 2));
      await tester.choose('Sure');
      await open(tester, ItemKind.topic);
      expect(find.text('Disorder'), findsOneWidget);
      expect(find.text('It never decreases.'), findsOneWidget);
      await tester.choose('Good');
      final review = world.graded.single;
      expect((review.confidence, review.answerMs), (95, 120000));
    });

    testWidgets('comparing without a text leaves nothing behind', (
      tester,
    ) async {
      await open(tester, ItemKind.topic);
      await tester.choose('Sure');
      await tester.choose('All topics');
      await tester.choose('Start');
      await tester.enterText(find.byType(TextInput), 'Disorder');
      await tester.choose('All topics');
      await tester.choose('Keep it and leave');
      await tester.choose('Continue');
      expect(find.text('Compare with my notes'), findsOneWidget);
    });

    testWidgets('another method starts afresh', (tester) async {
      await open(tester, ItemKind.topic);
      await tester.enterText(find.byType(TextInput), 'Disorder');
      await tester.choose('Sure');
      await tester.choose('Just rate it');
      for (final name in _names) {
        expect(find.text(name), findsNothing);
      }
      await tester.choose('Good');
      expect(world.graded.single.confidence, isNull);
    });

    testWidgets('a quiz has it, re-reading does not', (tester) async {
      for (var i = 1; i <= 3; i++) {
        world.card(topic, 'Q$i');
      }
      await open(tester, ItemKind.topic);
      await tester.choose('Re-read notes');
      expect(find.text('Guessing'), findsNothing);
      await tester.choose('Quiz');
      await key(tester, LogicalKeyboardKey.keyG);
      expect(find.text('Answer to Q1'), findsOneWidget);
      await tester.choose('Hard');
      expect(world.graded.single.confidence, 25);
    });

    testWidgets('letters typed into the text do nothing', (tester) async {
      await open(tester, ItemKind.topic);
      await key(tester, LogicalKeyboardKey.keyS);
      expect(find.text('Compare with my notes'), findsOneWidget);
    });
  });

  test('it never changes the schedule', () {
    final engine = ReviewEngine(targetRecall: 0.9);
    Map<int, DateTime> next(int? confidence) => engine.preview(ItemKind.card, [
      Review(
        id: 'r',
        itemId: 'c',
        kind: ItemKind.card,
        grade: 3,
        at: DateTime.utc(2026, 12, 20),
        confidence: confidence,
        method: ReviewMethod.card,
      ),
    ], DateTime.utc(2026, 12, 26));
    expect(next(25), next(null));
    expect(next(95), next(null));
  });
}
