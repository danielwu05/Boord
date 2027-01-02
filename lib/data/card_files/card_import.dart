import '../models.dart';
import '../repo.dart';
import 'card_file.dart';

/// What to do with a card that has the same question as one in its deck.
enum SameCard { skip, update, keepBoth }

/// What an import did, with what it made, so that it can be undone.
class CardImport {
  const CardImport({
    required this.added,
    required this.updated,
    required this.skipped,
    required this.made,
  });

  final int added, updated, skipped;

  /// The new cards, topics and tags.
  final List<Model> made;
}

/// Adds the cards of a file, in one commit. They go to [topicId], or to the
/// topics that the file names, which are made when they are missing.
///
/// Throws if the store cannot write. Then nothing has changed.
CardImport importCards(
  Repos repos,
  List<FileCard> cards, {
  String? topicId,
  List<String> tags = const [],
  SameCard same = SameCard.skip,
  bool withReviews = true,
  required String fallbackTopic,
  required String message,
  required int Function(List<Tag> all) nextColor,
}) => repos.commit(message, (batch) {
  final made = <Model>[];
  T add<T extends Model>(T item) {
    final saved = batch.save(item);
    made.add(saved);
    return saved;
  }

  final topics = {
    for (final topic in repos.of(RecordTypes.topic).all())
      topic.name.trim().toLowerCase(): topic.id,
  };
  String topicOf(String name) {
    final full = name.isEmpty ? fallbackTopic : name;
    return topics[full.toLowerCase()] ??= add(Topic(id: '', name: full)).id;
  }

  final allTags = [...repos.of(RecordTypes.tag).all()];
  final tagIds = {for (final tag in allTags) tag.name.toLowerCase(): tag.id};
  String tagOf(String name) => tagIds[name.toLowerCase()] ??= () {
    final tag = add(Tag(id: '', name: name, color: nextColor(allTags)));
    allTags.add(tag);
    return tag.id;
  }();

  String key(String topic, String front) => '$topic\n${front.trim()}';
  final here = <String, Flashcard>{
    for (final card in repos.of(RecordTypes.flashcard).all())
      key(card.topicId, card.front): card,
  };
  // The same line twice in one file is one card.
  final seen = <(String, String, String)>{};
  var added = 0, updated = 0, skipped = 0;
  for (final card in cards) {
    final topic = topicId ?? topicOf(card.topic);
    if (!seen.add((topic, card.front, card.back))) {
      skipped++;
      continue;
    }
    final old = here[key(topic, card.front)];
    if (old != null && same == SameCard.skip) {
      skipped++;
      continue;
    }
    final ids = {
      if (old != null && same == SameCard.update) ...old.tags,
      ...card.tags.map(tagOf),
      ...tags,
    }.toList();
    if (old != null && same == SameCard.update) {
      batch.save(old.copyWith(back: card.back, tags: ids));
      updated++;
      continue;
    }
    final saved = add(
      Flashcard(
        id: '',
        topicId: topic,
        front: card.front,
        back: card.back,
        tags: ids,
      ),
    );
    added++;
    if (!withReviews) continue;
    for (final review in card.reviews) {
      batch.save(
        Review(
          id: '',
          itemId: saved.id,
          kind: ItemKind.card,
          grade: review.grade,
          at: review.at,
          method: ReviewMethod.card,
        ),
      );
    }
  }
  return CardImport(
    added: added,
    updated: updated,
    skipped: skipped,
    made: made,
  );
});

/// Takes back what an import added. Changed cards stay as they are, and so do
/// a topic and a tag that something else uses by now. Reviews are never
/// deleted, and those of deleted cards do not count.
void undoImport(Repos repos, CardImport done, {required String message}) =>
    repos.commit(message, (batch) {
      final ids = {for (final item in done.made) item.id};
      final usedTopics = <String>{}, usedTags = <String>{};
      for (final card in repos.of(RecordTypes.flashcard).all()) {
        if (ids.contains(card.id)) continue;
        usedTopics.add(card.topicId);
        usedTags.addAll(card.tags);
      }
      for (final session in repos.of(RecordTypes.studySession).all()) {
        usedTopics.add(session.topicId);
      }
      for (final event in repos.of(RecordTypes.calEvent).all()) {
        usedTags.addAll(event.tags);
      }
      for (final item in done.made) {
        if (!usedTopics.contains(item.id) && !usedTags.contains(item.id)) {
          batch.delete(item);
        }
      }
    });
