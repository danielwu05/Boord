import '../../core/day.dart';
import '../../data/models.dart';
import '../../review/engine.dart';
import '../../review/exams.dart';
import '../../review/history.dart';
import '../../review/queue.dart';

/// What to review on one day, and how many items the daily limit leaves for
/// later.
typedef DayQueue = ({ReviewQueue queue, int waiting});

const noReviews = (
  queue: ReviewQueue(dueCards: [], dueTopics: [], overdue: [], postponed: []),
  waiting: 0,
);

/// What the days after today will ask for, if every day's reviews are done.
///
/// Each day takes what waited and what comes due then, up to the daily limit,
/// and the rest waits for the next day. As in [buildQueue], what is remembered
/// least goes first. New cards, and when reviewed items return, are not
/// guessed.
///
/// Days are worked out one after the other, only as far as they are asked for.
class ReviewForecast {
  /// [postponed] is what today's limit left out. [dailyLimit] 0 means none.
  ReviewForecast({
    required this._engine,
    required this._today,
    required this._dailyLimit,
    required Iterable<Flashcard> cards,
    required Iterable<Topic> topics,
    required Iterable<QueueItem> postponed,
    required ReviewHistory history,
    required DateTime now,
    ExamDues? exams,
  }) {
    final late = {for (final item in postponed) (item.kind, item.itemId)};
    final tomorrow = _today.addDays(1).at(0);
    void add(ItemKind kind, String id) {
      final state = history.stateOf(kind, id, _engine, now);
      if (state == null) return;
      final item = (
        kind: kind,
        id: id,
        method: suggestedMethod(
          kind,
          history.lastReview(kind, id, now)!.method,
        ),
        state: state,
        due: exams?.due(kind, id, state) ?? state.due,
      );
      if (!item.due.isBefore(tomorrow)) {
        (_due[Day.of(item.due).diff(_today)] ??= []).add(item);
      } else if (late.contains((kind, id))) {
        _waiting.add(item);
      }
    }

    for (final card in cards) {
      add(ItemKind.card, card.id);
    }
    for (final topic in topics) {
      add(ItemKind.topic, topic.id);
    }
  }

  final ReviewEngine _engine;
  final Day _today;
  final int _dailyLimit;

  /// By days after today, as are [_days].
  final _due = <int, List<_Item>>{};
  final _days = <int, DayQueue>{};
  var _waiting = <_Item>[];
  int _next = 1;

  /// The reviews of [day], which is after today.
  DayQueue on(Day day) {
    final index = day.diff(_today);
    for (; _next <= index; _next++) {
      _waiting.addAll(_due.remove(_next) ?? const []);
      if (_waiting.isNotEmpty) _days[_next] = _take(_today.addDays(_next));
    }
    return _days[index] ?? noReviews;
  }

  /// Moves what is reviewed on [day] out of [_waiting].
  DayQueue _take(Day day) {
    // The time of the reviews is not known, so take the middle of the day.
    final noon = day.at(12).toUtc();
    final recall = [
      for (final item in _waiting) _engine.recall(item.state, noon),
    ];
    int compare(int a, int b) {
      final (one, other) = (_waiting[a], _waiting[b]);
      var order = recall[a].compareTo(recall[b]);
      if (order == 0) order = one.due.compareTo(other.due);
      return order != 0 ? order : one.id.compareTo(other.id);
    }

    var first = [for (var i = 0; i < _waiting.length; i++) i];
    var rest = <_Item>[];
    if (_dailyLimit > 0 && first.length > _dailyLimit) {
      first = _smallest(_dailyLimit, first, compare);
      final taken = first.toSet();
      rest = [
        for (final (i, item) in _waiting.indexed)
          if (!taken.contains(i)) item,
      ];
    }
    List<QueueItem> of(ItemKind kind) => [
      for (final i in first)
        if (_waiting[i] case final item when item.kind == kind)
          QueueItem(
            itemId: item.id,
            kind: kind,
            method: item.method,
            due: item.due,
            recall: recall[i],
          ),
    ];
    final queue = ReviewQueue(
      dueCards: of(ItemKind.card),
      dueTopics: of(ItemKind.topic),
      overdue: const [],
      postponed: const [],
    );
    _waiting = rest;
    return (queue: queue, waiting: rest.length);
  }
}

typedef _Item = ({
  ItemKind kind,
  String id,
  ReviewMethod method,
  MemoryState state,
  DateTime due,
});

/// The [count] smallest of [all], in order. Sorting everything for each day
/// would be slow when thousands of items wait.
List<int> _smallest(int count, List<int> all, int Function(int, int) compare) {
  final result = <int>[];
  for (final one in all) {
    if (result.length == count) {
      if (compare(one, result.last) >= 0) continue;
      result.removeLast();
    }
    var from = 0, to = result.length;
    while (from < to) {
      final middle = (from + to) ~/ 2;
      compare(result[middle], one) < 0 ? from = middle + 1 : to = middle;
    }
    result.insert(from, one);
  }
  return result;
}
