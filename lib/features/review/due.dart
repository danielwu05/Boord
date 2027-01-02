import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../review/history.dart';
import '../../review/queue.dart';

/// Whether a frame has been shown. Building the queue replays every review,
/// which would otherwise delay the first one.
final _hasFrameProvider = NotifierProvider<_HasFrame, bool>(_HasFrame.new);

class _HasFrame extends Notifier<bool> {
  @override
  bool build() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (ref.mounted) state = true;
      })
      ..ensureVisualUpdate();
    return false;
  }
}

/// Today's queue, or null until the first frame has been shown.
final dueProvider = Provider<ReviewQueue?>(
  (ref) => ref.watch(_hasFrameProvider) ? ref.watch(reviewQueueProvider) : null,
);

final cardsByIdProvider = Provider<Map<String, Flashcard>>(
  (ref) => {for (final card in ref.watch(flashcardsProvider)) card.id: card},
);

/// Whether an item of today's queue can be shown at [now].
///
/// What was already reviewed today is being learned and waits for its minute.
/// Anything else that is due later today can be reviewed at any time of the
/// day: its due time is only the time of day of the last review.
bool isReady(QueueItem item, ReviewHistory history, DateTime now) {
  final due = item.due;
  if (due == null || !due.isAfter(now)) return true;
  final last = history.lastReview(item.kind, item.itemId, now);
  return last == null || Day.of(last.at) != Day.of(now);
}

/// The next day with reviews after today, and how many there are.
typedef Upcoming = ({Day day, int count});

/// When the items with [ids] are due after today. [skip] are those that still
/// come up today. Items postponed today, and new cards, wait until tomorrow.
Upcoming? watchUpcoming(
  WidgetRef ref,
  ItemKind kind,
  Iterable<String> ids, {
  Set<String> skip = const {},
}) {
  final history = ref.watch(reviewHistoryProvider);
  final engine = ref.watch(reviewEngineProvider);
  final exams = ref.watch(examDuesProvider);
  final (dailyCap, newPerDay) = ref.watch(
    settingsProvider.select((s) => (s.dailyCap, s.newPerDay)),
  );
  final tomorrow = ref.watch(todayProvider).addDays(1);
  final now = ref.watch(clockProvider).now();
  final days = <Day, int>{};
  var unseen = 0;
  for (final id in ids) {
    if (skip.contains(id)) continue;
    final state = history.stateOf(kind, id, engine, now);
    if (state == null) {
      if (kind == ItemKind.card) unseen++;
      continue;
    }
    final due = Day.of(exams.due(kind, id, state));
    final day = due.compareTo(tomorrow) < 0 ? tomorrow : due;
    days[day] = (days[day] ?? 0) + 1;
  }
  if (unseen > 0 && newPerDay > 0) {
    final start = unseen < newPerDay ? unseen : newPerDay;
    days[tomorrow] = (days[tomorrow] ?? 0) + start;
  }
  if (days.isEmpty) return null;
  final first = days.keys.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
  final n = days[first]!;
  return (day: first, count: dailyCap > 0 && n > dailyCap ? dailyCap : n);
}
