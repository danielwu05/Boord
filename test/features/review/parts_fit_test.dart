import 'package:borrd/data/models.dart';
import 'package:borrd/features/review/card_done.dart';
import 'package:borrd/features/review/card_run.dart';
import 'package:borrd/features/review/controls.dart';
import 'package:borrd/features/review/topic_material.dart';
import 'package:borrd/features/review/topic_parts.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

/// The parts that only show after a step, which the page checks do not reach.
void main() {
  const long =
      'Verschränkungsentropieabschätzung im geschlossenen System, zweiter '
      'Teil der Vorlesung. ';

  testWidgets('a shown answer with its grades', (tester) async {
    await expectNoOverflowEverywhere(
      tester,
      (_) => onPage(
        Column(
          children: [
            CardFace(front: long * 2, back: long * 4),
            GradeBar(
              next: {
                1: testTime.add(const Duration(minutes: 10)),
                2: testTime.add(const Duration(days: 1)),
                3: testTime.add(const Duration(days: 340)),
                4: testTime.add(const Duration(days: 900)),
              },
              now: testTime,
              onGrade: (_) {},
            ),
          ],
        ),
      ),
    );
  });

  testWidgets('the end of the cards', (tester) async {
    final world = World();
    final card = world.card(world.topic(long), long);
    for (var grade = 1; grade <= 4; grade++) {
      world.reviewed(card, daysAgo: 0, grade: grade);
    }
    world.clock.advance(const Duration(hours: 10));
    await expectNoOverflowEverywhere(
      tester,
      (_) => onPage(
        CardsDone(
          waiting: const [],
          dueElsewhere: 1200,
          postponed: 1200,
          inScope: null,
          backLabel: 'Session',
          onBack: () {},
          after: Btn('Go on to 1,200 topics', primary: true, onPressed: () {}),
        ),
      ),
    );
  });

  testWidgets('quiz answers, comparison and a missing method', (tester) async {
    final material = TopicMaterial(
      topic: const Topic(id: 't', name: long, notes: long),
      sessions: const [],
      cards: [
        for (var i = 0; i < 3; i++)
          Flashcard(id: '$i', topicId: 't', front: long, back: long * 2),
      ],
    );
    await expectNoOverflowEverywhere(
      tester,
      (_) => onPage(
        Column(
          children: [
            PromptList(cards: material.cards, withAnswers: true),
            Comparison(written: long * 3, material: material),
            MethodProblem(
              text: 'This topic has no notes yet.',
              others: ReviewMethod.values.sublist(1, 5),
              onPick: (_) {},
            ),
          ],
        ),
      ),
    );
  });
}
