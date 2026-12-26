import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../ui/ui.dart';
import 'mastery.dart';
import 'prerequisites.dart';
import 'topic_dialogs.dart';
import 'topic_notes.dart';

/// Everything about one topic.
class TopicDetail extends StatefulWidget {
  const TopicDetail({
    super.key,
    required this.topic,
    required this.onBack,
    required this.onOpen,
    required this.onDeleted,
  });

  final Topic topic;
  final VoidCallback onBack;

  /// Opens another topic.
  final ValueChanged<Topic> onOpen;
  final void Function(Topic topic, {required bool canUndo}) onDeleted;

  @override
  State<TopicDetail> createState() => _TopicDetailState();
}

class _TopicDetailState extends State<TopicDetail> {
  final _notes = GlobalKey<TopicNotesState>();

  Future<void> _delete() async {
    _notes.currentState?.save();
    final container = ProviderScope.containerOf(context, listen: false);
    // With the notes just saved, for Undo.
    final topic = container.read(topicRepoProvider).get(widget.topic.id);
    if (topic == null) return;
    final onDeleted = widget.onDeleted;
    final result = await deleteTopic(context, topic);
    if (result.deleted) onDeleted(topic, canUndo: result.canUndo);
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.topic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: topic.name,
          actions: [
            Btn('Topics', icon: Icons.arrow_back, onPressed: widget.onBack),
            Btn('Rename', onPressed: () => openTopicDialog(context, topic)),
            Btn('Delete', onPressed: _delete),
            Btn(
              'Review',
              primary: true,
              onPressed: () => goTo(context, 'review', args: [topic]),
            ),
          ],
        ),
        TwoCol(
          first: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [_Overview(topic), _BuildsOn(topic, widget.onOpen)],
          ),
          second: TopicNotes(key: _notes, topic: topic),
        ),
        const SizedBox(height: 16),
        TwoCol(first: _Cards(topic), second: _Sessions(topic)),
      ],
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview(this.topic);

  final Topic topic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mastery = ref.watch(masteryProvider(topic.id));
    final count = ref.watch(cardCountProvider(topic.id));
    return Block(
      title: 'Mastery',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mastery == null)
            const Empty(
              'Not reviewed yet. Review it or log a graded session to see how '
              'well you remember it.',
            )
          else ...[
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                BigNumber(value: '$mastery%', label: 'average recall'),
                BigNumber(
                  value: fmt(count),
                  exact: full(count),
                  label: count == 1 ? 'card' : 'cards',
                ),
              ],
            ),
            const SizedBox(height: 10),
            ExcludeSemantics(child: ProgressBar(mastery / 100)),
          ],
        ],
      ),
    );
  }
}

class _BuildsOn extends ConsumerWidget {
  const _BuildsOn(this.topic, this.onOpen);

  final Topic topic;
  final ValueChanged<Topic> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(topicsProvider);
    final needed = [for (final id in topic.buildsOn.toSet()) ?topics.byId(id)];
    return Block(
      title: 'Builds on',
      trailing: Btn(
        'Change',
        small: true,
        onPressed: () => openPrerequisites(context, topic),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (needed.isEmpty)
            const Empty('Nothing yet. Add the topics to know before this one.'),
          for (final other in needed)
            ListRow(
              key: ValueKey(other.id),
              text: other.name,
              trailing: MasteryBar(other.id),
              onTap: () => onOpen(other),
            ),
        ],
      ),
    );
  }
}

class _Cards extends ConsumerWidget {
  const _Cards(this.topic);

  static const _shown = 8;

  final Topic topic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = [
      for (final card in ref.watch(flashcardsProvider))
        if (card.topicId == topic.id) card,
    ];
    return Block(
      title: 'Cards',
      trailing: list.isEmpty ? null : Text(full(list.length)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.isEmpty) const Empty('No cards yet.'),
          for (final card in list.take(_shown))
            ListRow(
              key: ValueKey(card.id),
              text: card.front,
              onTap: () => goTo(context, 'cards', args: card),
            ),
          MoreLine(list.length - _shown),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              list.isEmpty ? 'Add cards' : 'Open deck',
              small: true,
              onPressed: () => goTo(context, 'cards', args: topic),
            ),
          ),
        ],
      ),
    );
  }
}

class _Sessions extends ConsumerWidget {
  const _Sessions(this.topic);

  static const _shown = 8;

  final Topic topic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = [
      for (final session in ref.watch(studySessionsProvider))
        if (session.topicId == topic.id) session,
    ];
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final minutes = list.fold(0, (sum, session) => sum + session.minutes);
    return Block(
      title: 'Study sessions',
      trailing: list.isEmpty ? null : Text('${full(minutes)} min'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.isEmpty) const Empty('No sessions yet.'),
          for (final session in list.take(_shown))
            ListRow(
              key: ValueKey(session.id),
              text: formatShortDay(Day.of(session.at), order),
              sub: session.notes.isEmpty ? null : session.notes,
              trailing: Text('${full(session.minutes)} min'),
            ),
          MoreLine(list.length - _shown),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Log a session',
              small: true,
              onPressed: () => goTo(context, 'log', args: topic),
            ),
          ),
        ],
      ),
    );
  }
}

/// A topic's mastery at the end of a row.
class MasteryBar extends ConsumerWidget {
  const MasteryBar(this.topicId, {super.key});

  final String topicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mastery = ref.watch(masteryProvider(topicId));
    if (mastery == null) return const Text('Not reviewed');
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        ProgressBar(mastery / 100, width: 90, label: 'Average recall'),
        ExcludeSemantics(child: Text('$mastery%')),
      ],
    );
  }
}
