import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/features/stats/study_stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = Day(2026, 12, 26);
  final now = today.at(12);
  var id = 0;
  Review review(
    Day day,
    int grade, {
    String card = 'a',
    int hour = 9,
    int? ms,
    int? sure,
  }) => Review(
    id: '${id++}',
    itemId: card,
    kind: ItemKind.card,
    grade: grade,
    at: day.at(hour).toUtc(),
    answerMs: ms,
    confidence: sure,
    method: ReviewMethod.card,
  );
  StudyStats of(
    List<Review> reviews, {
    int days = 7,
    List<StudySession> sessions = const [],
    Set<String> cards = const {'a', 'b'},
  }) => StudyStats.of(
    reviews: reviews,
    sessions: sessions,
    cards: cards,
    today: today,
    days: days,
    now: now,
  );

  test('nothing gives nothing, not a made-up number', () {
    final stats = of([]);
    expect(stats.reviews, 0);
    expect(stats.retention.share, isNull);
    expect(stats.secondsPerCard, isNull);
    expect(stats.bestHour, isNull);
    expect((stats.streak, stats.longest, stats.struggling), (0, 0, 0));
  });

  test('only reviews after a night count for what was remembered', () {
    final stats = of([
      review(today.addDays(-2), 1),
      review(today.addDays(-2), 3, hour: 10),
      review(today.addDays(-1), 3),
      review(today, 1),
    ]);
    expect(stats.reviews, 4);
    expect((stats.retention.right, stats.retention.asked), (1, 2));
    expect(stats.grades, {1: 2, 2: 0, 3: 2, 4: 0});
  });

  test('the range has its first day, and not the day before', () {
    final reviews = [
      review(today.addDays(-7), 3),
      review(today.addDays(-6), 3),
      review(today.addDays(1), 3),
    ];
    final stats = of(reviews);
    expect(stats.reviews, 1);
    // What came before the range still says that it was seen before.
    expect(stats.retention.asked, 1);
    expect(stats.perDay, hasLength(2));
  });

  test('times, confidence, struggling cards and streaks', () {
    final stats = of(
      [
        for (var i = 1; i <= 4; i++) ...[
          review(today.addDays(-i), 1, ms: 4000, sure: 95),
          review(today.addDays(-i), 1, card: 'gone'),
        ],
        review(today.addDays(-20), 3, ms: 90000),
      ],
      sessions: [
        StudySession(
          id: 's',
          topicId: 't',
          minutes: 50,
          at: today.at(8).toUtc(),
        ),
        StudySession(
          id: 'old',
          topicId: 't',
          minutes: 10,
          at: today.addDays(-30).at(8).toUtc(),
        ),
      ],
    );
    expect(stats.secondsPerCard, 4);
    expect(stats.byConfidence[95]!.share, 0);
    expect(stats.struggling, 1);
    expect(stats.minutes, 50);
    expect((stats.streak, stats.longest), (5, 5));
  });

  test('the best hour needs enough reviews in two hours', () {
    List<Review> at(int hour, int right) => [
      for (var i = 0; i < 10; i++) ...[
        review(today.addDays(-2), 3, card: '$hour $i', hour: hour),
        review(
          today.addDays(-1),
          i < right ? 3 : 1,
          card: '$hour $i',
          hour: hour,
        ),
      ],
    ];
    expect(of(at(9, 9)).bestHour, isNull);
    expect(of([...at(9, 5), ...at(18, 9)]).bestHour, 18);
  });
}
