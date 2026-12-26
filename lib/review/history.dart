import '../data/models.dart';
import 'engine.dart';

/// All reviews by item, with the memory states computed from them.
///
/// Keep one for the life of the app and feed it changes with [add], [remove]
/// or [update]; only the items they touch are replayed again. A state is also
/// recomputed when it is asked for with another target recall, when a review
/// dated in the future comes of age, and when the time zone changes.
///
/// Reviews without a usable grade or time are not kept.
class ReviewHistory {
  ReviewHistory([Iterable<Review> reviews = const []]) {
    reviews.forEach(add);
  }

  final _byId = <String, Review>{};
  final _items = {for (final kind in ItemKind.values) kind: <String, _Item>{}};

  double? _targetRecall;
  DateTime? _now;
  late DateTime _limit;
  String? _zone;

  /// Goes up whenever every computed state becomes out of date.
  int _generation = 0;

  /// Adds [review], replacing an earlier one with the same id.
  void add(Review review) {
    final old = _byId[review.id];
    if (old != null) {
      if (_same(old, review)) return;
      remove(review.id);
    }
    if (!review.counts) return;
    _byId[review.id] = review;
    (_items[review.kind]![review.itemId] ??= _Item()).add(review);
  }

  /// Removes the review with this id, if there is one.
  void remove(String reviewId) {
    final review = _byId.remove(reviewId);
    if (review == null) return;
    final items = _items[review.kind]!;
    final item = items[review.itemId]!..remove(reviewId);
    if (item.reviews.isEmpty) items.remove(review.itemId);
  }

  /// Makes this hold exactly [reviews]. Use it when only the full list is at
  /// hand; states of items without changes are kept.
  void update(Iterable<Review> reviews) {
    final gone = _byId.keys.toSet();
    for (final r in reviews) {
      gone.remove(r.id);
      add(r);
    }
    gone.forEach(remove);
  }

  /// The reviews of one item, oldest first, including future-dated ones.
  /// Suitable for [ReviewEngine.preview].
  List<Review> reviewsOf(ItemKind kind, String itemId) =>
      List.unmodifiable(_items[kind]![itemId]?.sorted ?? const <Review>[]);

  /// The latest review of an item that counts at [now].
  Review? lastReview(ItemKind kind, String itemId, DateTime now) {
    final item = _items[kind]![itemId];
    final known = item?.knownUntil(_limitFor(now)) ?? 0;
    return known == 0 ? null : item!.sorted[known - 1];
  }

  /// Same as [ReviewEngine.stateOf] for the reviews of one item.
  MemoryState? stateOf(
    ItemKind kind,
    String itemId,
    ReviewEngine engine,
    DateTime now,
  ) {
    final item = _items[kind]![itemId];
    if (item == null) return null;
    if (engine.targetRecall != _targetRecall) {
      _targetRecall = engine.targetRecall;
      _generation++;
    }
    final known = item.knownUntil(_limitFor(now));
    if (item.generation != _generation || item.known != known) {
      item
        ..state = engine.stateOf(kind, item.sorted, now)
        ..known = known
        ..generation = _generation;
    }
    return item.state;
  }

  /// The items with a review from [from] until just before [to] that counts at
  /// [now]. `isFirst` tells that they had none before [from].
  Iterable<({ItemKind kind, String itemId, bool isFirst})> reviewedBetween(
    DateTime from,
    DateTime to,
    DateTime now,
  ) sync* {
    final limit = _limitFor(now);
    for (final MapEntry(key: kind, value: items) in _items.entries) {
      for (final MapEntry(key: itemId, value: item) in items.entries) {
        final reviews = item.sorted;
        var i = item.knownUntil(limit) - 1;
        while (i >= 0 && !reviews[i].at.isBefore(to)) {
          i--;
        }
        if (i < 0 || reviews[i].at.isBefore(from)) continue;
        yield (
          kind: kind,
          itemId: itemId,
          isFirst: !reviews.first.at.isBefore(from),
        );
      }
    }
  }

  /// The time after which reviews do not count yet at [now]. Remembered,
  /// because a queue asks for the same [now] once per item and arithmetic on
  /// local times is slow.
  DateTime _limitFor(DateTime now) {
    if (identical(now, _now)) return _limit;
    _now = now;
    // Due dates follow the local calendar.
    final local = now.toLocal();
    final zone = '${local.timeZoneName} ${local.timeZoneOffset}';
    if (zone != _zone) {
      _zone = zone;
      _generation++;
    }
    return _limit = now.toUtc().add(clockTolerance);
  }
}

class _Item {
  final reviews = <Review>[];
  bool _isSorted = true;

  MemoryState? state;

  /// How many reviews [state] was computed from; -1 when it is out of date.
  int known = -1;
  int generation = -1;

  List<Review> get sorted {
    if (!_isSorted) {
      reviews.sort(compareReviews);
      _isSorted = true;
    }
    return reviews;
  }

  void add(Review review) {
    reviews.add(review);
    _isSorted = false;
    known = -1;
  }

  void remove(String id) {
    reviews.removeWhere((r) => r.id == id);
    known = -1;
  }

  /// How many reviews, from the oldest, are not after [limit].
  int knownUntil(DateTime limit) {
    final all = sorted;
    var count = all.length;
    while (count > 0 && all[count - 1].at.isAfter(limit)) {
      count--;
    }
    return count;
  }
}

// Model equality goes through JSON maps, which is slow for a long history.
bool _same(Review a, Review b) =>
    identical(a, b) ||
    a.itemId == b.itemId &&
        a.kind == b.kind &&
        a.grade == b.grade &&
        a.at.isAtSameMomentAs(b.at) &&
        a.method == b.method &&
        a.answerMs == b.answerMs &&
        a.confidence == b.confidence;
