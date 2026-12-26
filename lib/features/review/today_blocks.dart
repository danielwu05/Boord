import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../topics/mastery.dart';
import 'cards_part.dart';
import 'due.dart';
import 'topic_material.dart';
import 'topics_part.dart';
import 'when.dart';

const _rows = 5;

/// Today's reviews by topic, with the button that starts them.
class ReviewBlock extends ConsumerWidget {
  const ReviewBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(dueProvider);
    const title = 'Review queue';
    if (queue == null) return const Block(title: title, child: SizedBox());
    final cards = ref.watch(cardsByIdProvider);
    final topics = {for (final t in ref.watch(topicsProvider)) t.id: t};
    // The topics of today's items, those that fade first on top.
    final ids = <String>{
      for (final item in queue.dueTopics) item.itemId,
      for (final item in queue.dueCards) ?cards[item.itemId]?.topicId,
    }.where(topics.containsKey).toList();
    final due = queue.dueCards.length + queue.dueTopics.length;
    final isNew = ref.watch(
      reviewsProvider.select((reviews) => reviews.isEmpty),
    );
    return Block(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          DueNumbers(
            due: due,
            dueLabel: 'due today',
            overdue: queue.overdue.length,
          ),
          if (due == 0)
            Empty(
              isNew
                  ? 'Nothing to review. Log a study session to start your '
                        'first topic.'
                  : 'Nothing left to review today.',
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final id in ids.take(_rows))
                  ListRow(
                    text: topics[id]!.name,
                    trailing: MasteryBar(topicId: id),
                  ),
                MoreLine(ids.length - _rows),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Start review session',
              primary: true,
              onPressed: due == 0 ? null : () => goTo(context, 'review'),
            ),
          ),
        ],
      ),
    );
  }
}

/// How well a topic is remembered, or nothing before its first review.
class MasteryBar extends ConsumerWidget {
  const MasteryBar({super.key, required this.topicId});

  final String topicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mastery = ref.watch(masteryProvider(topicId));
    if (mastery == null) return const Text('new');
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        ProgressBar(mastery / 100, width: 90, label: 'Mastery'),
        ExcludeSemantics(child: Text('$mastery%')),
      ],
    );
  }
}

/// The topics from the study log that are fading.
class RecapBlock extends ConsumerWidget {
  const RecapBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(dueProvider);
    const title = 'Review what you studied';
    if (queue == null) return const Block(title: title, child: SizedBox());
    final all = queue.dueTopics;
    final today = ref.watch(todayProvider);
    return Block(
      title: title,
      trailing: Text(count(all.length, 'topic')),
      child: all.isEmpty
          ? const Empty(
              'Nothing to revisit yet. Logged sessions show up here when '
              'their recall starts to drop.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sessions from your study log that the model says are '
                  'fading now.',
                  style: body(
                    context,
                    size: 13.6,
                    color: BorrdTheme.of(context).mute,
                  ),
                ),
                const SizedBox(height: 4),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final line in watchTopicLines(
                      ref,
                      all.take(4).toList(),
                    ))
                      ListRow(
                        text: line.topic.name,
                        trailing: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(agoText(line.lastDay, today)),
                            ChipLabel(methodNames[line.method]!),
                          ],
                        ),
                      ),
                    MoreLine(all.length - 4),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Btn(
                    'Review these topics',
                    small: true,
                    onPressed: () =>
                        goTo(context, 'review', args: ItemKind.topic),
                  ),
                ),
              ],
            ),
    );
  }
}
