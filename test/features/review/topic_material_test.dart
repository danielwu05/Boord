import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/features/review/topic_material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TopicMaterial material({String notes = '', int cards = 0, String? log}) =>
      TopicMaterial(
        topic: Topic(id: 't', name: 'Entropy', notes: notes),
        sessions: [
          StudySession(
            id: 's',
            topicId: 't',
            minutes: 20,
            notes: log ?? '',
            at: DateTime(2026, 12, 3, 9),
          ),
          StudySession(
            id: 'x',
            topicId: 'other',
            minutes: 20,
            notes: 'Not this topic',
            at: DateTime(2026, 12, 3, 9),
          ),
        ],
        cards: [
          for (var i = 0; i < cards; i++)
            Flashcard(id: 'c$i', topicId: 't', front: 'Q$i', back: 'A$i'),
          const Flashcard(id: 'o', topicId: 'other', front: 'Q', back: 'A'),
        ],
      );

  test('an empty topic can only be rated', () {
    final empty = material(notes: '  \n');
    expect(empty.usable, [ReviewMethod.rate]);
    expect(empty.methodFor(ReviewMethod.blurt), ReviewMethod.rate);
    expect(empty.problem(ReviewMethod.notes), 'This topic has no notes yet.');
  });

  test('a quiz needs three cards', () {
    expect(
      material(cards: 1).problem(ReviewMethod.quiz),
      'This topic has only 1 card. A quiz needs at least 3.',
    );
    expect(material(cards: 3).problem(ReviewMethod.quiz), isNull);
  });

  test('notes come from the topic and its study sessions', () {
    final both = material(notes: 'Rule', log: 'Example');
    expect(both.notes, [
      (day: null, text: 'Rule'),
      (day: Day(2026, 12, 3), text: 'Example'),
    ]);
    expect(both.methodFor(ReviewMethod.quiz), ReviewMethod.blurt);
    expect(both.methodFor(ReviewMethod.notes), ReviewMethod.notes);
  });

  test('a quiz asks the cards that fade first, new ones last', () {
    final prompts = material(cards: 7).prompts(
      (card) => switch (card.id) {
        'c6' => 0.3,
        'c0' => null,
        _ => 0.8,
      },
    );
    expect([for (final c in prompts) c.id], ['c6', 'c1', 'c2', 'c3', 'c4']);
  });
}
