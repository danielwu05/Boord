import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../review/queue.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'card_done.dart';
import 'drafts.dart';
import 'due.dart';
import 'topic_material.dart';
import 'when.dart';

/// A topic to review, as lists show it.
typedef TopicLine = ({Topic topic, ReviewMethod method, Day lastDay});

/// The due topics, with the method each will open with.
List<TopicLine> watchTopicLines(WidgetRef ref, List<QueueItem> items) {
  final topics = {for (final t in ref.watch(topicsProvider)) t.id: t};
  final sessions = <String, List<StudySession>>{};
  for (final session in ref.watch(studySessionsProvider)) {
    (sessions[session.topicId] ??= []).add(session);
  }
  final cards = <String, List<Flashcard>>{};
  for (final card in ref.watch(flashcardsProvider)) {
    (cards[card.topicId] ??= []).add(card);
  }
  final history = ref.watch(reviewHistoryProvider);
  final now = ref.watch(clockProvider).now();
  return [
    for (final item in items)
      if (topics[item.itemId] case final topic?)
        (
          topic: topic,
          method: TopicMaterial(
            topic: topic,
            sessions: sessions[topic.id] ?? const [],
            cards: cards[topic.id] ?? const [],
          ).methodFor(item.method),
          lastDay: Day.of(
            history.lastReview(ItemKind.topic, topic.id, now)?.at ?? now,
          ),
        ),
  ];
}

int _minutes(List<TopicLine> lines) =>
    lines.fold(0.0, (sum, line) => sum + reviewMinutes(line.method)).ceil();

int watchTopicMinutes(WidgetRef ref, List<QueueItem> items) =>
    _minutes(watchTopicLines(ref, items));

/// The second half of the session.
class TopicsPart extends ConsumerWidget {
  const TopicsPart({super.key, required this.queue, required this.onStart});

  final ReviewQueue queue;
  final ValueChanged<String> onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = watchTopicLines(ref, queue.dueTopics);
    final done = _doneToday(ref, {for (final line in left) line.topic.id});
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final dailyCap = ref.watch(settingsProvider.select((s) => s.dailyCap));
    final engine = ref.watch(reviewEngineProvider);
    final history = ref.watch(reviewHistoryProvider);
    final now = ref.watch(clockProvider).now();
    final drafts = ref.watch(draftsProvider);
    final postponed = queue.postponed
        .where((item) => item.kind == ItemKind.topic)
        .length;
    final next = left.isNotEmpty
        ? null
        : watchUpcoming(ref, ItemKind.topic, [
            for (final topic in ref.watch(topicsProvider)) topic.id,
          ]);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);

    String result(Review review) {
      final state = history.stateOf(ItemKind.topic, review.itemId, engine, now);
      final again = state == null
          ? ''
          : ' · next ${dayText(Day.of(state.due), today, order)}';
      return '${gradeNames[review.grade]}$again';
    }

    return Block(
      title: 'Topics you studied',
      trailing: left.isEmpty
          ? null
          : Text(
              '${full(left.length)} left · '
              'about ${minutesText(_minutes(left))}',
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (left.isEmpty && done.isEmpty)
            const Empty(
              'Nothing to revisit. Topics show up here when their recall '
              'starts to drop.',
            )
          else ...[
            if (left.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'From your study log, fading now. Recall what you can, '
                  'compare with your notes, then grade it like a card.',
                  style: quiet,
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (topic, review) in done)
                  CheckRow(
                    value: true,
                    text: topic.name,
                    strike: true,
                    sub: result(review),
                  ),
                for (final (i, line) in left.indexed)
                  ListRow(
                    text: line.topic.name,
                    sub: [
                      agoText(line.lastDay, today),
                      if (drafts.has(line.topic.id))
                        'unfinished text'
                      else ...[
                        methodNames[line.method]!,
                        '${reviewMinutes(line.method).round()} min',
                      ],
                    ].join(' · '),
                    trailing: Btn(
                      drafts.has(line.topic.id) ? 'Continue' : 'Start',
                      small: true,
                      primary: i == 0,
                      onPressed: () => onStart(line.topic.id),
                    ),
                  ),
              ],
            ),
          ],
          if (postponed > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                postponedText(postponed, 'topic', dailyCap),
                style: quiet,
              ),
            ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Next: ${count(next.count, 'topic')} '
                '${dayText(next.day, today, order)}.',
                style: quiet,
              ),
            ),
        ],
      ),
    );
  }

  /// Topics whose last review today came from a session like this one, with
  /// that review.
  List<(Topic, Review)> _doneToday(WidgetRef ref, Set<String> left) {
    final start = ref.watch(todayProvider).at(0);
    final topics = ref.watch(topicsProvider);
    final last = <String, Review>{};
    for (final review in ref.watch(reviewsProvider).reversed) {
      if (review.at.isBefore(start)) break;
      if (review.kind == ItemKind.topic && review.counts) {
        last.putIfAbsent(review.itemId, () => review);
      }
    }
    return [
      for (final review in last.values.toList().reversed)
        if (review.method != ReviewMethod.session &&
            !left.contains(review.itemId))
          if (topics.byId(review.itemId) case final topic?) (topic, review),
    ];
  }
}
