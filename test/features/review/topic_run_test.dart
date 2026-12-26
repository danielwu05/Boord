import 'package:borrd/data/models.dart';
import 'package:borrd/features/review/review_page.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

void main() {
  late World world;

  setUp(() => world = World());

  Topic studied(String name, {String notes = '', int daysAgo = 40}) {
    final topic = world.topic(name, notes: notes);
    world.reviewed(topic, daysAgo: daysAgo);
    return topic;
  }

  Future<void> open(WidgetTester tester, {Object? args}) async {
    await pumpAt(tester, onPage(const ReviewPage(), args: args));
    await tester.pump();
  }

  testWidgets('writing it down, comparing and grading', (tester) async {
    final topic = studied('Entropy', notes: 'It never decreases.');
    await open(tester);
    expect(find.text('about 10 min in total'), findsOneWidget);
    await tester.choose('Start');
    expect(find.textContaining('Topic 1 of 1'), findsOneWidget);
    expect(find.text('It never decreases.'), findsNothing);
    expect(find.text('Good'), findsNothing);
    await tester.enterText(find.byType(TextInput), 'Disorder grows');
    world.clock.advance(const Duration(minutes: 3));
    await tester.choose('Compare with my notes');
    expect(find.text('Disorder grows'), findsOneWidget);
    expect(find.text('It never decreases.'), findsOneWidget);
    await tester.choose('Good');

    final review = world.graded.single;
    expect((review.itemId, review.kind), (topic.id, ItemKind.topic));
    expect((review.method, review.grade), (ReviewMethod.blurt, 3));
    expect(review.answerMs, 3 * 60 * 1000);
    expect(
      find.text('Every topic is reviewed for today. Nice work.'),
      findsOneWidget,
    );
    expect(find.textContaining('Good · next'), findsOneWidget);
    expect(world.store.deviceValue('review.drafts'), isNull);
  });

  testWidgets('digits typed into the text do not grade', (tester) async {
    studied('Entropy', notes: 'N');
    await open(tester, args: ItemKind.topic);
    expect(find.byType(TextInput), findsOneWidget);
    // Ready to type at once.
    expect(
      tester
          .state<EditableTextState>(find.byType(EditableText))
          .widget
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Compare with my notes'), findsOneWidget);
    expect(world.graded, isEmpty);
    await tester.choose('Compare with my notes');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump(const Duration(milliseconds: 400));
    expect(world.graded.single.grade, 3);
  });

  testWidgets('unfinished text is there again after a restart', (tester) async {
    studied('Entropy', notes: 'N');
    await open(tester, args: ItemKind.topic);
    await tester.enterText(find.byType(TextInput), 'Half a thought');
    await tester.pump(const Duration(milliseconds: 600));
    await open(tester);
    expect(find.textContaining('unfinished text'), findsOneWidget);
    await tester.choose('Continue');
    expect(find.text('Half a thought'), findsOneWidget);
  });

  testWidgets('text is stored at once when the app goes to the background', (
    tester,
  ) async {
    studied('Entropy', notes: 'N');
    await open(tester, args: ItemKind.topic);
    await tester.enterText(find.byType(TextInput), 'Half');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(world.store.deviceValue('review.drafts'), contains('Half'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('asks before leaving with unfinished text', (tester) async {
    studied('Entropy', notes: 'N');
    await open(tester, args: ItemKind.topic);
    await tester.enterText(find.byType(TextInput), 'Half a thought');
    await tester.choose('All topics');
    await tester.choose('Stay here');
    expect(find.text('Half a thought'), findsOneWidget);

    // The system's back button asks too.
    ProviderScope.containerOf(tester.element(find.byType(ReviewPage)))
        .read(backStepsProvider)
        .take();
    await tester.pump();
    await tester.choose('Keep it and leave');
    expect(find.text('Continue'), findsOneWidget);
    await tester.choose('Continue');
    await tester.choose('All topics');
    await tester.choose('Delete it');
    expect(find.text('Start'), findsOneWidget);
    expect(world.store.deviceValue('review.drafts'), isNull);

    await tester.choose('Start');
    await tester.choose('All topics');
    expect(find.text('Keep what you wrote?'), findsNothing);
  });

  testWidgets('the next topic is ready to type in too', (tester) async {
    studied('A', notes: 'N');
    studied('B', notes: 'N');
    await open(tester, args: ItemKind.topic);
    await tester.choose('Compare with my notes');
    expect(find.text('(nothing written)'), findsOneWidget);
    await tester.choose('Good');
    expect(find.textContaining('Topic 2 of 2'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('a quiz asks the cards of the topic', (tester) async {
    final topic = studied('Entropy');
    for (var i = 1; i <= 3; i++) {
      world.card(topic, 'Q$i');
    }
    await open(tester, args: ItemKind.topic);
    await tester.choose('Quiz');
    expect(find.text('Q2'), findsOneWidget);
    expect(find.text('Answer to Q2'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Answer to Q2'), findsOneWidget);
    await tester.choose('Hard');
    expect(world.graded.single.method, ReviewMethod.quiz);
  });

  testWidgets('says when a method lacks cards or notes, and offers others', (
    tester,
  ) async {
    final topic = studied('Entropy');
    await open(tester, args: ItemKind.topic);
    // Nothing to compare with, so it opens with the one method that works.
    expect(find.text('How well do you still know Entropy?'), findsOneWidget);
    await tester.choose('Re-read notes');
    expect(find.textContaining('This topic has no notes yet.'), findsOneWidget);
    expect(find.text('Good'), findsNothing);
    world.card(topic, 'Q1');
    await open(tester, args: ItemKind.topic);
    await tester.choose('Quiz');
    expect(find.textContaining('has only 1 card.'), findsOneWidget);
    await tester.tap(find.widgetWithText(Btn, 'Just rate it'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.choose('Easy');
    expect(world.graded.single.method, ReviewMethod.rate);
  });

  testWidgets('a double tap grades only one of two topics', (tester) async {
    studied('A');
    studied('B');
    await open(tester, args: ItemKind.topic);
    final good = tester.getCenter(find.text('Good'));
    await tester.tapAt(good);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(good);
    await tester.pump(const Duration(milliseconds: 80));
    expect(world.graded, hasLength(1));
    expect(find.textContaining('Topic 2 of 2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('reviews the topics it was given, due or not', (tester) async {
    final a = studied('A', daysAgo: 1);
    final b = world.topic('B');
    await open(tester, args: [b, a]);
    expect(find.text('Topic 1 of 2 · B'), findsOneWidget);
    await tester.choose('Good');
    expect(find.text('Topic 2 of 2 · A'), findsOneWidget);
    await tester.choose('Good');
    expect([for (final r in world.graded) r.itemId], [b.id, a.id]);
    expect(find.text('Topics you studied'), findsOneWidget);
  });

  testWidgets('a topic deleted during its review makes way', (tester) async {
    final a = studied('A');
    await open(tester, args: ItemKind.topic);
    await tester.runAsync(() async {
      world.repos.commit('Deleted a topic', (batch) => batch.delete(a));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    expect(find.text('This topic was deleted.'), findsOneWidget);
    await tester.choose('Go on');
    expect(find.text('Topics you studied'), findsOneWidget);
  });

  testWidgets('goes from the cards on to the topics', (tester) async {
    final topic = studied('Entropy');
    world.card(topic, 'Q1');
    await open(tester);
    await tester.choose('Start cards');
    await tester.choose('Show answer');
    await tester.choose('Easy');
    await tester.choose('Go on to 1 topic');
    expect(find.textContaining('Topic 1 of 1'), findsOneWidget);
  });

  testWidgets('a new install says what to do', (tester) async {
    await open(tester);
    expect(find.textContaining('No cards yet.'), findsOneWidget);
    expect(find.textContaining('Nothing to revisit.'), findsOneWidget);
    await expectNoOverflowEverywhere(tester, (_) => onPage(const ReviewPage()));
  });

  group('fits everywhere', () {
    late Topic long;

    setUp(() {
      world.settings((s) => s.copyWith(dailyCap: 6));
      for (var i = 0; i < 8; i++) {
        final topic = studied(
          'Thermodynamics and statistical mechanics of irreversible '
          'processes, part $i',
          notes: i == 0
              ? 'Verschränkungsentropieabschätzung im geschlossenen System. ' *
                    5
              : '',
          daysAgo: 60 - i,
        );
        if (i == 0) long = topic;
        for (var j = 0; j < 3; j++) {
          world.card(
            topic,
            'Explain why the entropy of an isolated system never decreases '
            '($j)',
          );
        }
      }
    });

    testWidgets('overview', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const ReviewPage()),
      );
    });

    testWidgets('writing', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => onPage(const ReviewPage(), args: [long]),
      );
    });

    for (final (method, button) in [
      ('Quiz', 'Show answers'),
      ('Write it down', 'Compare with my notes'),
    ]) {
      testWidgets('$method, compared', (tester) async {
        for (final size in [phone, tablet, desktop]) {
          for (final scale in [1.0, 1.6]) {
            await pumpAt(
              tester,
              onPage(const ReviewPage(), args: [long]),
              size: size,
              textScale: scale,
            );
            await tester.pump();
            await tester.choose(method);
            await tester.choose(button);
            expect(find.text('How did it go?'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }
      });
    }
  });
}
