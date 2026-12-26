import '../../core/day.dart';
import '../../data/models.dart';
import 'when.dart';

const methodNames = {
  ReviewMethod.blurt: 'Write it down',
  ReviewMethod.quiz: 'Quiz',
  ReviewMethod.notes: 'Re-read notes',
  ReviewMethod.rate: 'Just rate it',
};

/// Notes on a topic: its own, or with a [day] those of a study session.
typedef Note = ({Day? day, String text});

/// What there is to review a topic with.
class TopicMaterial {
  TopicMaterial({
    required Topic topic,
    required Iterable<StudySession> sessions,
    required Iterable<Flashcard> cards,
  }) : notes = [
         if (topic.notes.trim().isNotEmpty)
           (day: null, text: topic.notes.trim()),
         for (final session in sessions)
           if (session.topicId == topic.id && session.notes.trim().isNotEmpty)
             (day: Day.of(session.at), text: session.notes.trim()),
       ],
       cards = [
         for (final card in cards)
           if (card.topicId == topic.id) card,
       ];

  static const leastPrompts = 3;
  static const mostPrompts = 5;

  final List<Note> notes;
  final List<Flashcard> cards;

  /// Why [method] cannot be used, or null when it can.
  String? problem(ReviewMethod method) => switch (method) {
    ReviewMethod.blurt when notes.isEmpty && cards.isEmpty =>
      'This topic has no notes or cards to compare with yet.',
    ReviewMethod.quiz when cards.isEmpty =>
      'This topic has no cards yet. A quiz needs at least $leastPrompts.',
    ReviewMethod.quiz when cards.length < leastPrompts =>
      'This topic has only ${count(cards.length, 'card')}. '
          'A quiz needs at least $leastPrompts.',
    ReviewMethod.notes when notes.isEmpty => 'This topic has no notes yet.',
    _ => null,
  };

  List<ReviewMethod> get usable => [
    for (final method in methodNames.keys)
      if (problem(method) == null) method,
  ];

  /// [suggested] if it can be used, and otherwise the first that can.
  ReviewMethod methodFor(ReviewMethod suggested) =>
      usable.contains(suggested) ? suggested : usable.first;

  /// The cards to ask in a quiz: those with the lowest recall first, and those
  /// without one, which were never learned, last.
  List<Flashcard> prompts(double? Function(Flashcard card) recallOf) {
    final recall = {for (final card in cards) card: recallOf(card) ?? 2.0};
    final sorted = [...cards]
      ..sort((a, b) {
        final order = recall[a]!.compareTo(recall[b]!);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    return sorted.take(mostPrompts).toList();
  }
}
