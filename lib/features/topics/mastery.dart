import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';

/// How well a topic is remembered now, from 0 to 100: the average predicted
/// recall of its reviewed cards and of the topic itself. Null while neither was
/// ever reviewed, and for an unknown id.
///
/// It is computed again after changes to its own cards and reviews, on a new
/// day and when the app resumes.
final masteryProvider = Provider.autoDispose.family<int?, String>((
  ref,
  topicId,
) {
  ref.watch(todayProvider);
  final clock = ref.watch(clockProvider);
  final engine = ref.watch(reviewEngineProvider);
  final cards = ref.watch(_cardsByTopicProvider.select((all) => all[topicId]));
  // The history keeps the state of an item until it changes. Comparing them
  // is quick; only the topic that has a new one goes on.
  final states = ref.watch(
    reviewHistoryProvider.select((history) {
      final now = clock.now();
      return _Same([
        history.stateOf(ItemKind.topic, topicId, engine, now),
        for (final card in cards?.items ?? const <String>[])
          history.stateOf(ItemKind.card, card, engine, now),
      ]);
    }),
  );

  final now = clock.now();
  var sum = 0.0;
  var count = 0;
  for (final state in states.items.nonNulls) {
    sum += engine.recall(state, now);
    count++;
  }
  return count == 0 ? null : (sum / count * 100).round();
});

/// How many cards a topic has.
final cardCountProvider = Provider.autoDispose.family<int, String>(
  (ref, topicId) => ref.watch(
    _cardsByTopicProvider.select((all) => all[topicId]?.items.length ?? 0),
  ),
);

/// The ids of the cards of each topic, grouped once for all topics.
final _cardsByTopicProvider = Provider<Map<String, _Same<String>>>((ref) {
  final groups = <String, List<String>>{};
  for (final card in ref.watch(flashcardsProvider)) {
    (groups[card.topicId] ??= []).add(card.id);
  }
  return groups.map((topicId, cards) => MapEntry(topicId, _Same(cards)));
});

/// A list that equals another one with equal items, for `select`.
@immutable
class _Same<T> {
  const _Same(this.items);

  final List<T> items;

  @override
  bool operator ==(Object other) =>
      other is _Same<T> && listEquals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);
}
