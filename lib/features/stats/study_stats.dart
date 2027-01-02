import '../../core/day.dart';
import '../../core/streak.dart';
import '../../data/models.dart';
import '../../review/engine.dart';

/// How many times something was asked and remembered.
class Hits {
  int asked = 0, right = 0;

  void add(Review review) {
    asked++;
    if (review.grade > 1) right++;
  }

  /// From 0 to 1, or null when nothing was asked.
  double? get share => asked == 0 ? null : right / asked;
}

/// What the reviews and study sessions say, without guessing anything that was
/// not recorded.
class StudyStats {
  StudyStats._();

  /// The [days] up to and with [today]. [cards] are the ids of the cards that
  /// still exist.
  factory StudyStats.of({
    required Iterable<Review> reviews,
    required Iterable<StudySession> sessions,
    required Set<String> cards,
    required Day today,
    required int days,
    required DateTime now,
  }) {
    final stats = StudyStats._();
    final from = today.addDays(1 - days);
    final limit = now.add(clockTolerance);
    final sorted = [
      for (final review in reviews)
        if (review.counts && !review.at.isAfter(limit)) review,
    ]..sort(compareReviews);

    final studied = <Day>{};
    final last = <(ItemKind, String), Day>{};
    final failed = <String, int>{};
    var answerMs = 0, answered = 0;
    for (final review in sorted) {
      final local = review.at.toLocal();
      final day = Day.of(local);
      studied.add(day);
      stats.perDay.update(day, (n) => n + 1, ifAbsent: () => 1);
      final before = last[(review.kind, review.itemId)];
      last[(review.kind, review.itemId)] = day;
      if (review.kind == ItemKind.card && review.grade == 1) {
        failed.update(review.itemId, (n) => n + 1, ifAbsent: () => 1);
      }
      if (day.compareTo(from) < 0) continue;
      stats.reviews++;
      stats.grades[review.grade] = stats.grades[review.grade]! + 1;
      // Only after a night it says something about memory.
      if (before != null && before.compareTo(day) < 0) {
        stats.retention.add(review);
        stats.byHour[local.hour].add(review);
      }
      if (review.confidence case final sure?) {
        (stats.byConfidence[sure] ??= Hits()).add(review);
      }
      if (review.kind == ItemKind.card) {
        if (review.answerMs case final ms? when ms > 0) {
          answerMs += ms;
          answered++;
        }
      }
    }
    for (final session in sessions) {
      if (session.at.millisecondsSinceEpoch <= 0 || session.at.isAfter(limit)) {
        continue;
      }
      final day = Day.of(session.at);
      studied.add(day);
      if (day.compareTo(from) >= 0) stats.minutes += session.minutes;
    }
    return stats
      ..secondsPerCard = answered == 0 ? null : answerMs / answered / 1000
      ..struggling = failed.entries
          .where((e) => e.value >= struggles && cards.contains(e.key))
          .length
      ..streak = currentStreak(studied, today)
      ..longest = bestStreak(studied);
  }

  /// A card that was forgotten this often needs help.
  static const struggles = 4;

  /// An hour of the day says something from this many reviews on.
  static const enoughForHour = 10;

  int reviews = 0, minutes = 0;

  /// Reviews of something last seen on an earlier day.
  final retention = Hits();
  final grades = {1: 0, 2: 0, 3: 0, 4: 0};

  /// By how sure the user was, in percent.
  final byConfidence = <int, Hits>{};
  final byHour = [for (var i = 0; i < 24; i++) Hits()];

  /// Over all time, as are the numbers below.
  final perDay = <Day, int>{};
  double? secondsPerCard;
  int struggling = 0, streak = 0, longest = 0;

  /// The hour with the best recall, or null while no two hours can be compared.
  int? get bestHour {
    final known = [
      for (final (hour, hits) in byHour.indexed)
        if (hits.asked >= enoughForHour) hour,
    ];
    if (known.length < 2) return null;
    return known.reduce((a, b) => byHour[b].share! > byHour[a].share! ? b : a);
  }
}
