import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../review/due.dart';

/// A topic with its cards.
class Deck {
  Deck({required this.id, required this.name, required this.topic});

  /// The id of the topic, or [none].
  final String id;
  final String name;

  /// Null for [none].
  final Topic? topic;

  final cards = <Flashcard>[];

  /// The ids of the cards due today.
  final due = <String>{};

  /// The ids of the tags on its cards.
  final tagIds = <String>{};

  /// The deck of cards whose topic no longer exists.
  static const none = '';
}

/// Every deck by name, and last the cards without a topic, if there are any.
/// Topics without cards are decks too, so that cards can be added to them.
///
/// With a tag id, only the cards with that tag, and only decks that have some.
final decksProvider = Provider.autoDispose.family<List<Deck>, String?>((
  ref,
  tagId,
) {
  final decks = {
    for (final topic in ref.watch(topicsProvider))
      topic.id: Deck(id: topic.id, name: topic.name, topic: topic),
  };
  final rest = Deck(id: Deck.none, name: 'Cards without a topic', topic: null);
  final due = {
    for (final item in ref.watch(dueProvider)?.dueCards ?? const [])
      item.itemId,
  };
  for (final card in ref.watch(flashcardsProvider)) {
    if (tagId != null && !card.tags.contains(tagId)) continue;
    final deck = decks[card.topicId] ?? rest;
    deck.cards.add(card);
    deck.tagIds.addAll(card.tags);
    if (due.contains(card.id)) deck.due.add(card.id);
  }
  return [
    for (final deck in decks.values)
      if (tagId == null || deck.cards.isNotEmpty) deck,
    if (rest.cards.isNotEmpty) rest,
  ];
});

/// How many cards have each tag.
final tagCountsProvider = Provider.autoDispose<Map<String, int>>((ref) {
  final counts = <String, int>{};
  for (final card in ref.watch(flashcardsProvider)) {
    for (final id in card.tags.toSet()) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  return counts;
});
