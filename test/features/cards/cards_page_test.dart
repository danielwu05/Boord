import 'dart:convert';

import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/features/cards/cards_page.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../review/support.dart';

void main() {
  late World world;

  setUp(() => world = World());

  Future<void> open(WidgetTester tester, {Object? args}) async {
    await pumpAt(tester, appPage('cards', args: args));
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
    expect(find.text('Deleted the card "Better question"'), findsOneWidget);
    await press(tester, 'Undo');
    expect(cards().single.back, 'Synced');
    expect(find.text('Better question'), findsOneWidget);
    expect(find.textContaining('Deleted the card'), findsNothing);
  });

  testWidgets('undo leaves a card alone that is there again', (tester) async {
    final topic = world.topic('Physics');
    final card = world.card(topic, 'Q1');
    await open(tester, args: topic);
    await press(tester, 'Q1');
    await press(tester, 'Delete card');
    world.repos.commit('Sync', (b) => b.save(card.copyWith(back: 'Newer')));
    await press(tester, 'Undo');
    expect(cards().single.back, 'Newer');
  });

  testWidgets('says why undoing failed, and can try again', (tester) async {
    final topic = world.topic('Physics');
    world.card(topic, 'Q1');
    await open(tester, args: topic);
    await press(tester, 'Q1');
    await press(tester, 'Delete card');
    world.disk.failsCommits = true;
    await press(tester, 'Undo');
    expect(find.textContaining('could not be undone'), findsOneWidget);
    world.disk.failsCommits = false;
    await press(tester, 'Undo');
    expect(cards(), hasLength(1));
  });

  testWidgets('the Undo bar makes way for a review', (tester) async {
    final topic = world.topic('Physics');
    world
      ..card(topic, 'Q1')
      ..card(topic, 'Q2');
    await open(tester, args: topic);
    await press(tester, 'Q1');
    await press(tester, 'Delete card');
    expect(find.text('Undo'), findsOneWidget);
    await press(tester, 'Review 1 card');
    expect(find.text('Show answer'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('two taps on "Save and add another" add one card', (
    tester,
  ) async {
    await open(tester, args: world.topic('Physics'));
    await press(tester, 'Add card');
    await type(tester, 'Front', 'Q1');
    await type(tester, 'Back', 'A1');
    final button = find.text('Save and add another');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(cards().single.front, 'Q1');
    await type(tester, 'Front', 'Q2');
    await type(tester, 'Back', 'A2');
    // Nor do two on "Save" close more than the dialog.
    final save = find.text('Save');
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(cards(), hasLength(2));
    expect(find.text('Deck · 2 cards'), findsOneWidget);
  });

  testWidgets('what cannot be saved or deleted is said, and stays', (
    tester,
  ) async {
    final topic = world.topic('Physics');
    await open(tester, args: topic);
    await press(tester, 'Add card');
    await type(tester, 'Front', 'Q1');
    await type(tester, 'Back', 'A1');
    for (final button in ['Save', 'Save and add another']) {
      world.disk.failsCommits = true;
      await press(tester, button);
      expectAnnounced(tester, 'This could not be saved.');
      expect(find.text('Q1'), findsOneWidget);
      expect(cards(), isEmpty);
    }
    world.disk.failsCommits = false;
    await press(tester, 'Save');
    expect(find.text('New card'), findsNothing);
    await press(tester, 'Q1');
    world.disk.failsCommits = true;
    await press(tester, 'Delete card');
    expectAnnounced(tester, 'This could not be deleted.');
    expect(find.text('Edit card'), findsOneWidget);
    expect(cards(), hasLength(1));
  });

  testWidgets('a tag that cannot be saved is said, and stays', (tester) async {
    await open(tester);
    await press(tester, '+ Tag');
    await tester.enterText(find.byType(TextInput), 'Exam');
    await tester.pump();
    world.disk.failsCommits = true;
    await press(tester, 'Add');
    expectAnnounced(tester, 'This could not be saved.');
    world.disk.failsCommits = false;
    await press(tester, 'Add');
    expect(world.repos.of(RecordTypes.tag).all().single.name, 'Exam');
  });

  group('a typed tag name', () {
    List<Tag> tags() => world.repos.of(RecordTypes.tag).all();

    Future<void> typeTag(WidgetTester tester, String text) async {
      await press(tester, '+ Tag');
      await tester.enterText(find.byType(EditableText).last, text);
      await tester.pump();
    }

    testWidgets('is added with the card, in one commit', (tester) async {
      await open(tester, args: world.topic('Physics'));
      await press(tester, 'Add card');
      await type(tester, 'Front', 'Q1');
      await type(tester, 'Back', 'A1');
      await typeTag(tester, 'Exam ');
      final before = world.store.history(limit: -1).length;
      await press(tester, 'Save and add another');
      expect(world.store.history(limit: -1), hasLength(before + 1));
      expect(tags().single.name, 'Exam');
      expect(cards().single.tags, [tags().single.id]);
      expect(find.text('+ Tag'), findsOneWidget);
      // It is kept for the next card, and a known name adds no second tag.
      await type(tester, 'Front', 'Q2');
      await type(tester, 'Back', 'A2');
      await typeTag(tester, 'exam');
      await press(tester, 'Save');
      expect(tags(), hasLength(1));
      expect(cards().last.tags, [tags().single.id]);
    });

    testWidgets('counts as unsaved text', (tester) async {
      final topic = world.topic('Physics');
      world.card(topic, 'Q1');
      await open(tester, args: topic);
      await press(tester, 'Q1');
      await typeTag(tester, 'Exam');
      await press(tester, 'Close');
      expect(find.text('Discard your changes?'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(find.text('Exam'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('+ Tag'), findsOneWidget);
      await press(tester, 'Close');
      expect(find.text('Discard your changes?'), findsNothing);
    });

    testWidgets('that is too long is not cut or dropped', (tester) async {
      await open(tester, args: world.topic('Physics'));
      await press(tester, 'Add card');
      await type(tester, 'Front', 'Q1');
      await type(tester, 'Back', 'A1');
      await typeTag(tester, 'x' * 41);
      expect(find.textContaining('up to 40 letters'), findsOneWidget);
      final save = find.widgetWithText(Btn, 'Save');
      expect(tester.widget<Btn>(save).onPressed, isNull);
    });
  });

  testWidgets('typed text survives a change of page, too', (tester) async {
    await pumpAt(
      tester,
      Consumer(
        builder: (_, ref, _) {
          final visit = ref.watch(navProvider);
          return PageHost(key: ValueKey(visit), visit: visit);
        },
      ),
    );
    goTo(tester.element(find.byType(PageHost)), 'cards');
    await tester.pumpAndSettle();
    await press(tester, 'Add card');
    await type(tester, 'Front', 'Half a question');
    goTo(tester.element(find.byType(PageHost)), 'log');
    await tester.pumpAndSettle();
    expect(find.byType(CardsPage), findsNothing);
    await press(tester, 'Cancel');
    expect(find.text('Half a question'), findsOneWidget);
    await press(tester, 'Close');
    await press(tester, 'Discard');
    expect(find.text('New card'), findsNothing);
  });

  group('after the app was closed', () {
    String? kept() => world.store.deviceValue('cards.drafts');

    testWidgets('a new card is offered again', (tester) async {
      final topic = world.topic('Physics');
      world.topic('Biology');
      await open(tester, args: topic);
      await press(tester, 'Add card');
      await type(tester, 'Front', 'Half a question');
      await press(tester, '+ Tag');
      await tester.enterText(find.byType(EditableText).last, 'Exam');
      await tester.pump(const Duration(seconds: 1));
      await open(tester);
      await press(tester, 'Add card');
      expect(find.textContaining('not saved last time'), findsOneWidget);
      expect(find.text('Half a question'), findsOneWidget);
      await type(tester, 'Back', 'A');
      await press(tester, 'Save');
      expect(cards().single.topicId, topic.id);
      expect(cards().single.tags, hasLength(1));
      expect(kept(), isNull);
      await press(tester, 'Add card');
      expect(find.textContaining('not saved last time'), findsNothing);
    });

    /// As if [entry] had been typed before a restart.
    void leave(String id, Map<String, Object?> entry) =>
        world.store.setDeviceValue('cards.drafts', jsonEncode({id: entry}));

    testWidgets('discarding a new card also leaves its topic', (tester) async {
      final physics = world.topic('Physics'), biology = world.topic('Biology');
      for (final discard in [false, true]) {
        await open(tester, args: physics);
        await press(tester, 'Add card');
        await type(tester, 'Front', 'Half a question');
        await tester.pump(const Duration(seconds: 1));
        await open(tester, args: biology);
        await press(tester, 'Add card');
        expect(
          find.text('This was not saved last time. Its topic is "Physics".'),
          findsOneWidget,
        );
        if (discard) await press(tester, 'Discard it');
        await type(tester, 'Front', 'Q');
        await type(tester, 'Back', 'A');
        // Cards of the same moment have no fixed order.
        final before = {for (final card in cards()) card.id};
        await press(tester, 'Save');
        expect(
          cards().singleWhere((card) => !before.contains(card.id)).topicId,
          (discard ? biology : physics).id,
        );
      }
    });

    testWidgets('a deleted topic is left to be chosen', (tester) async {
      final physics = world.topic('Physics');
      final card = world.card(physics, 'Q1');
      final entry = {'front': 'Q', 'back': 'A', 'topicId': 'gone'};
      Btn save() => tester.widget<Btn>(find.widgetWithText(Btn, 'Save'));
      leave('', entry);
      await open(tester, args: physics);
      await press(tester, 'Add card');
      expect(find.text('Choose a topic'), findsOneWidget);
      expect(save().onPressed, isNull);
      // Also after another change and restart.
      await type(tester, 'Front', 'Q?');
      await tester.pump(const Duration(seconds: 1));
      await open(tester, args: physics);
      await press(tester, 'Add card');
      expect(find.text('Choose a topic'), findsOneWidget);
      await press(tester, 'Discard it');
      expect(find.text('Choose a topic'), findsNothing);
      leave(card.id, entry);
      await open(tester, args: card);
      expect(find.text('Choose a topic'), findsOneWidget);
      expect(save().onPressed, isNull);
    });

    testWidgets('says when the card was changed since', (tester) async {
      final topic = world.topic('Physics');
      final card = world.card(topic, 'Q1');
      const since = 'This card was changed since';
      await open(tester, args: card);
      await type(tester, 'Front', 'Mine');
      await tester.pump(const Duration(seconds: 1));
      world.save(card.copyWith(back: 'Newer back'));
      await open(tester, args: card);
      expect(find.textContaining('not saved last time'), findsOneWidget);
      expect(find.textContaining(since), findsNothing);

      world.save(card.copyWith(front: 'Theirs', back: 'Newer back'));
      // It is still said after more typing and another restart.
      for (var i = 0; i < 2; i++) {
        await open(tester, args: card);
        expect(
          find.textContaining('$since. Saving replaces its newer front.'),
          findsOneWidget,
        );
        await type(tester, 'Front', 'Mine $i');
        await tester.pump(const Duration(seconds: 1));
      }
      await press(tester, 'Discard it');
      expect(find.textContaining(since), findsNothing);
      expect(find.text('Theirs'), findsWidgets);
      await press(tester, 'Close');
      expect(cards().single.front, 'Theirs');
    });

    testWidgets('is forgotten when the card has caught up with it', (
      tester,
    ) async {
      final topic = world.topic('Physics');
      final card = world.card(topic, 'Q1');
      await open(tester, args: card);
      await type(tester, 'Front', 'Mine');
      await tester.pump(const Duration(seconds: 1));
      world.save(card.copyWith(front: 'Mine'));
      await open(tester, args: card);
      expect(kept(), isNull);
      await type(tester, 'Front', 'Mine, better');
      await tester.pump(const Duration(seconds: 1));
      await open(tester, args: card);
      expect(find.textContaining('not saved last time'), findsOneWidget);
      expect(find.textContaining('changed since'), findsNothing);
    });

    testWidgets('says while it cannot be stored', (tester) async {
      await open(tester);
      await press(tester, 'Add card');
      world.disk.failsDeviceValues = true;
      await type(tester, 'Front', 'Half a question');
      await tester.pump(const Duration(seconds: 1));
      expectAnnounced(tester, 'This could not be saved.');
      // Nothing is lost when there is no text.
      await type(tester, 'Front', '');
      expect(find.textContaining('could not be saved'), findsNothing);
      await type(tester, 'Front', 'Half');
      world.disk.failsDeviceValues = false;
      await tester.pump(const Duration(seconds: 6));
      expect(find.textContaining('could not be saved'), findsNothing);
      expect(kept(), contains('Half'));
    });

    testWidgets('changes to a card that is gone are dropped at a later start', (
      tester,
    ) async {
      final card = world.card(world.topic('Physics'), 'Q1');
      leave(card.id, {'front': 'Better question'});
      world.repos.commit('Test', (batch) => batch.delete(card));
      await open(tester);
      await press(tester, 'Add card');
      expect(kept(), contains('Better question'));
      await open(tester);
      await press(tester, 'Add card');
      expect(kept(), isNull);
      // A new card has no id, and always stays.
      leave('', {'front': 'Half a question'});
      for (var i = 0; i < 3; i++) {
        await open(tester);
        await press(tester, 'Add card');
        expect(find.text('Half a question'), findsOneWidget);
      }
    });

    testWidgets('it can start empty instead', (tester) async {
      await open(tester);
      await press(tester, 'Add card');
      await type(tester, 'Front', 'Half a question');
      await type(tester, 'Name of the new topic', 'Physics');
      await tester.pump(const Duration(seconds: 1));
      await open(tester);
      await press(tester, 'Add card');
      expect(find.text('Physics'), findsOneWidget);
      await press(tester, 'Discard it');
      expect(find.text('Half a question'), findsNothing);
      expect(find.text('Physics'), findsNothing);
      expect(kept(), isNull);
      await press(tester, 'Close');
      expect(find.text('Discard this card?'), findsNothing);
    });

    testWidgets('changes to a card are offered on the newest version', (
      tester,
    ) async {
      final topic = world.topic('Physics');
      final card = world.card(topic, 'Q1');
      world.card(topic, 'Q2');
      await open(tester, args: topic);
      await press(tester, 'Q1');
      await type(tester, 'Front', 'Better question');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(kept(), contains('Better question'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      world.repos.commit('Sync', (b) => b.save(card.copyWith(back: 'Synced')));
      await open(tester, args: topic);
      await press(tester, 'Q2');
      expect(find.textContaining('not saved last time'), findsNothing);
      await press(tester, 'Close');
      await press(tester, 'Q1');
      expect(find.text('Better question'), findsOneWidget);
      expect(find.text('Synced'), findsWidgets);
      await press(tester, 'Save');
      expect(
        (cards().first.front, cards().first.back),
        ('Better question', 'Synced'),
      );
      expect(kept(), isNull);
    });

    testWidgets('nothing is left once it was discarded', (tester) async {
      await open(tester);
      await press(tester, 'Add card');
      await type(tester, 'Front', 'Half a question');
      await tester.pump(const Duration(seconds: 1));
      expect(kept(), isNotNull);
      await press(tester, 'Close');
      await press(tester, 'Discard');
      expect(kept(), isNull);
    });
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
    expect(
      find.text('1 card is still due outside this review.'),
      findsOneWidget,
    );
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

    testWidgets('the editor with text from last time and a problem', (
      tester,
    ) async {
      for (final size in [phone, tablet, desktop]) {
        for (final scale in [1.0, 1.6]) {
          world.disk.failsCommits = false;
          await pumpAt(
            tester,
            appPage('cards', args: card),
            size: size,
            textScale: scale,
          );
          await tester.pumpAndSettle();
          await type(tester, 'Front', 'What is it? ' * 9);
          await tester.pump(const Duration(seconds: 1));
          await pumpAt(
            tester,
            appPage('cards', args: card),
            size: size,
            textScale: scale,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('not saved last time'), findsOneWidget);
          world.disk.failsCommits = true;
          await press(tester, 'Save');
          expect(find.textContaining('could not be saved'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('the editor', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const CardsPage(), args: card),
      );
    });
  });
}
