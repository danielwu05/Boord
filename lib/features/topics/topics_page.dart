import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/module.dart' show textMatches;
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/undo.dart';
import '../../ui/ui.dart';
import 'held_notes.dart';
import 'mastery.dart';
import 'topic_detail.dart';
import 'topic_dialogs.dart';

/// The list of topics, or the one that is open.
class TopicsPage extends ConsumerStatefulWidget {
  const TopicsPage({super.key});

  @override
  ConsumerState<TopicsPage> createState() => _TopicsPageState();
}

class _TopicsPageState extends ConsumerState<TopicsPage> {
  /// The ids of the topics opened one from another. Empty shows the list.
  final _open = <String>[];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (argsOf<Topic>(context) case final topic?) _open.add(topic.id);
  }

  void _back() => setState(_open.removeLast);

  void _deleted(DeletedTopic deleted) {
    if (!mounted) return;
    setState(_open.clear);
    final repos = ref.read(reposProvider);
    final (:topic, cards: list) = deleted;
    showUndo(
      context,
      list.isEmpty
          ? 'Deleted "${topic.name}"'
          : 'Deleted "${topic.name}" and its ${cards(list.length)}',
      () => repos.commit('Restored the topic "${topic.name}"', (batch) {
        batch.save(topic);
        for (final card in list) {
          batch.save(card);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    while (_open.isNotEmpty && topics.byId(_open.last) == null) {
      _open.removeLast();
    }
    final topic = _open.isEmpty ? null : topics.byId(_open.last);
    return OnBack(
      onBack: topic == null ? null : _back,
      child: topic == null
          ? _TopicList(onOpen: (topic) => setState(() => _open.add(topic.id)))
          : TopicDetail(
              key: ValueKey(topic.id),
              topic: topic,
              onBack: _back,
              onOpen: (other) => setState(() => _open.add(other.id)),
              onDeleted: _deleted,
            ),
    );
  }
}

class _TopicList extends ConsumerStatefulWidget {
  const _TopicList({required this.onOpen});

  final ValueChanged<Topic> onOpen;

  @override
  ConsumerState<_TopicList> createState() => _TopicListState();
}

class _TopicListState extends ConsumerState<_TopicList> {
  static const _step = 30;

  int _shown = _step;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final recall = ref.watch(_averageProvider);
    final found = topics
        .where((topic) => textMatches(topic.name, _query))
        .toList();
    final counts = [
      for (final topic in found.take(_shown))
        cards(ref.watch(cardCountProvider(topic.id))),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Topics',
          sub: topics.isEmpty
              ? null
              : [
                  '${full(topics.length)} tracked',
                  if (recall != null) 'average recall $recall%',
                ].join(' · '),
          actions: [
            Btn(
              'Topic',
              icon: Icons.add,
              primary: true,
              onPressed: () => createTopic(context),
            ),
          ],
        ),
        const HeldTopics(),
        Block(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (topics.length > 10)
                Field(
                  label: 'Find a topic',
                  child: TextInput(
                    onChanged: (text) => setState(() {
                      _query = text.trim();
                      _shown = _step;
                    }),
                  ),
                ),
              if (topics.isEmpty)
                const Empty(
                  'No topics yet. They appear when you log a session or add '
                  'cards.',
                )
              else if (found.isEmpty)
                const Empty('No topic has this name.'),
              for (final topic in found.take(_shown))
                ListRow(
                  key: ValueKey(topic.id),
                  text: topic.name,
                  trailing: _Numbers(topic.id, counts),
                  onTap: () => widget.onOpen(topic),
                ),
              if (found.length > _shown) ...[
                MoreLine(found.length - _shown),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Btn(
                    'Show more',
                    small: true,
                    onPressed: () => setState(() => _shown += _step),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Numbers extends ConsumerWidget {
  const _Numbers(this.topicId, this.counts);

  final String topicId;

  /// The card counts of all rows, as shown.
  final List<String> counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: 12,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      MasteryBar(topicId),
      ColumnText(
        cards(ref.watch(cardCountProvider(topicId))),
        among: counts,
        atEnd: true,
      ),
    ],
  );
}

/// The average mastery of the topics that were reviewed.
final _averageProvider = Provider.autoDispose<int?>((ref) {
  final known = [
    for (final topic in ref.watch(topicsProvider))
      ?ref.watch(masteryProvider(topic.id)),
  ];
  if (known.isEmpty) return null;
  return (known.reduce((a, b) => a + b) / known.length).round();
});
