import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/features/cards/cards_page.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../review/support.dart';

void main() {
  late World world;

  setUp(() => world = World());

  Future<void> open(WidgetTester tester, {Object? args}) async {
    await pumpAt(tester, onPage(const CardsPage(), args: args));
    await tester.pumpAndSettle();
  }

  List<Flashcard> cards() => world.repos.of(RecordTypes.flashcard).all();
  List<Topic> topics() => world.repos.of(RecordTypes.topic).all();
  String lastMessage() => world.store.history(limit: 1).single.message;

  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Field && w.label == label),
    matching: find.byType(TextInput),
  );

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(field(label), text);
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, String text) async {
    await tester.choose(text);
    await tester.pumpAndSettle();
  }

  testWidgets('the first card also names its topic, in one commit', (
    tester,
  ) async {
    await open(tester);
    expect(find.textContaining('No decks yet.'), findsOneWidget);
    await press(tester, 'Add card');
    await type(tester, 'Front', 'What is entropy? ');
    await type(tester, 'Back', 'Disorder');
    final save = find.widgetWithText(Btn, 'Save');
    expect(tester.widget<Btn>(save).onPressed, isNull);
    await type(tester, 'Name of the new topic', 'Thermodynamics');
    await press(tester, 'Save');
    expect(topics().single.name, 'Thermodynamics');
    final card = cards().single;
    expect((card.front, card.back), ('What is entropy?', 'Disorder'));
    expect(card.topicId, topics().single.id);
    expect(world.store.history(limit: -1), hasLength(1));
    expect(lastMessage(), 'Added a card to "Thermodynamics"');
    expect(find.text('Thermodynamics'), findsOneWidget);
    expect(find.text('1 due'), findsOneWidget);
  });

  testWidgets('adds several cards to the same new topic', (tester) async {
    await open(tester);
    await press(tester, 'Add card');
    await type(tester, 'Front', 'Q1');
    await type(tester, 'Back', 'A1');
    await type(tester, 'Name of the new topic', 'Physics');
    await press(tester, 'Save and add another');
    expect(find.text('Added to Physics.'), findsOneWidget);
    await type(tester, 'Front', 'Q2');
    await type(tester, 'Back', 'A2');
    await press(tester, 'Save');
    expect([for (final c in cards()) c.front], ['Q1', 'Q2']);
    expect(topics(), hasLength(1));
  });

  testWidgets('a dialog closed with typed text asks, and gives it back', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Add card');
    await type(tester, 'Front', 'Half a question');
    await press(tester, 'Close');
    expect(find.text('Discard this card?'), findsOneWidget);
    await press(tester, 'Cancel');
    expect(find.text('Half a question'), findsOneWidget);
    // A tap beside the dialog.
    await tester.tapAt(const Offset(200, 10));
    await tester.pumpAndSettle();
    await press(tester, 'Discard');
    expect(find.text('New card'), findsNothing);
    expect(cards(), isEmpty);
    await press(tester, 'Add card');
    await press(tester, 'Close');
    expect(find.text('Discard this card?'), findsNothing);
  });

  testWidgets('edits only what changed, and deletes with undo', (tester) async {
    final topic = world.topic('Physics');
    final card = world.card(topic, 'Q1');
    await open(tester, args: topic);
    expect(find.text('Deck · 1 card'), findsOneWidget);
    await press(tester, 'Q1');
    // Another device changes the back while the editor is open.
    world.repos.commit('Sync', (b) => b.save(card.copyWith(back: 'Synced')));
    await type(tester, 'Front', 'Better question');
    await press(tester, 'Save');
    expect(
      (cards().single.front, cards().single.back),
      ('Better question', 'Synced'),
    );

    await press(tester, 'Better question');
    await press(tester, 'Delete card');
    expect(cards(), isEmpty);
    expect(find.text('Card deleted.'), findsOneWidget);
    await press(tester, 'Undo');
    expect(cards().single.back, 'Synced');
    expect(find.text('Better question'), findsOneWidget);
    expect(find.text('Card deleted.'), findsNothing);
  });

  testWidgets('opens the card it was given', (tester) async {
    final card = world.card(world.topic('Physics'), 'Q1');
    await open(tester, args: card);
    expect(find.text('Edit card'), findsOneWidget);
    expect(find.text('Deck · 1 card'), findsOneWidget);
  });

  testWidgets('a deleted card or topic as argument is no problem', (
    tester,
  ) async {
    const card = Flashcard(id: 'x', topicId: 'y', front: 'Q', back: 'A');
    await open(tester, args: card);
    expect(find.text('Flashcards'), findsOneWidget);
    await open(
      tester,
      args: const Topic(id: 'y', name: 'Gone'),
    );
    expect(find.text('Flashcards'), findsOneWidget);
  });

  testWidgets('cards of a deleted topic stay reachable', (tester) async {
    world.save(
      const Flashcard(id: '', topicId: 'gone', front: 'Q1', back: 'A1'),
    );
    await open(tester);
    await press(tester, 'Cards without a topic');
    await press(tester, 'Q1');
    await type(tester, 'Back', 'A2');
    await press(tester, 'Save');
    expect(cards().single.back, 'A2');
    await press(tester, 'Decks');
    await press(tester, 'Start review');
    expect(find.text('Q1'), findsOneWidget);
  });

  testWidgets('only the ticked decks are reviewed, also after a restart', (
    tester,
  ) async {
    final a = world.topic('Algebra'), b = world.topic('Biology');
    world
      ..card(a, 'QA')
      ..card(b, 'QB1')
      ..card(b, 'QB2');
    await open(tester);
    expect(find.text('Start review'), findsOneWidget);
    await tester.tap(find.byType(CheckBox).first);
    await tester.pump();
    expect(find.text('Review 2 cards'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    await open(tester);
    await press(tester, 'Review 2 cards');
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Card 1 of 2'), findsOneWidget);
    await press(tester, 'Show answer');
    await press(tester, 'Easy');
    await press(tester, 'Show answer');
    await press(tester, 'Easy');
    expect(find.text('1 card is still due outside this review.'), findsOneWidget);
    await tester.tap(find.widgetWithText(Btn, 'Decks').first);
    await tester.pumpAndSettle();
    await press(tester, 'Select all');
    expect(find.text('Continue review'), findsOneWidget);
    await press(tester, 'Clear');
    final button = tester.widget<Btn>(
      find.widgetWithText(Btn, 'Pick a deck with cards due'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('tags are made, given to cards and filter decks', (tester) async {
    final a = world.topic('Algebra'), b = world.topic('Biology');
    world
      ..card(a, 'QA1')
      ..card(a, 'QA2')
      ..card(b, 'QB');
    await open(tester);
    await press(tester, '+ Tag');
    await tester.enterText(find.byType(TextInput), 'Exam');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final tag = world.repos.of(RecordTypes.tag).all().single;
    expect(tag.name, 'Exam');
    expect(lastMessage(), 'Added the tag "Exam"');
    // The same name again, in other letters, makes no second tag.
    await press(tester, '+ Tag');
    await tester.enterText(find.byType(TextInput), 'exam');
    await tester.pump();
    await press(tester, 'Add');
    expect(world.repos.of(RecordTypes.tag).all(), hasLength(1));

    await press(tester, 'Algebra');
    await press(tester, 'QA1');
    await press(tester, 'Exam');
    await press(tester, 'Save');
    await press(tester, 'Decks');
    expect(cards().first.tags, [tag.id]);

    await tester.tap(find.widgetWithText(TagPill, 'Exam'));
    await tester.pumpAndSettle();
    expect(find.text('Decks · Exam'), findsOneWidget);
    expect(find.text('Biology'), findsNothing);
    expect(find.text('1 due'), findsOneWidget);
    await press(tester, 'Start review');
    expect(find.text('Algebra · Exam'), findsOneWidget);
    expect(find.text('Card 1 of 1'), findsOneWidget);
    await press(tester, 'Decks');
    await press(tester, 'Clear filter');
    expect(find.text('Biology'), findsOneWidget);
  });

  testWidgets('says when the next review is', (tester) async {
    final card = world.card(world.topic('Physics'), 'Q1');
    world.reviewed(card, daysAgo: 0, grade: 4);
    world.clock.advance(const Duration(hours: 9));
    await open(tester);
    expect(find.textContaining('No cards due. Next review '), findsOneWidget);
  });

  group('fits everywhere', () {
    const long =
        'Thermodynamics and statistical mechanics of irreversible '
        'processes, second part';

    testWidgets('empty', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const CardsPage()),
      );
    });

    late Topic topic;
    late Flashcard card;

    setUp(() {
      final tags = [
        for (final name in ['Exam', 'Chapters one to five of the big book'])
          world.save(Tag(id: '', name: name)).id,
      ];
      for (var i = 0; i < 6; i++) {
        topic = world.topic('$long $i');
        for (var j = 0; j < 4; j++) {
          card = world.card(
            topic,
            'Verschränkungsentropieabschätzung im geschlossenen System? ' *
                (j + 1),
            tags: tags,
          );
          if (j == 0) world.reviewed(card, daysAgo: 20);
        }
      }
      world.settings((s) => s.copyWith(dailyCap: 3));
    });

    testWidgets('decks', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const CardsPage()),
      );
    });

    testWidgets('one deck', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const CardsPage(), args: topic),
      );
    });

    testWidgets('the editor', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const CardsPage(), args: card),
      );
    });
  });
}
