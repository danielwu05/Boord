import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/module.dart' show textMatches;
import '../../ui/ui.dart';

/// Whether [topicId] builds on [otherId], directly or through other topics.
bool buildsUpon(Iterable<Topic> topics, String topicId, String otherId) {
  final byId = {for (final topic in topics) topic.id: topic};
  final seen = <String>{};
  // Two devices can make a loop together, so no topic is visited twice.
  final open = [...?byId[topicId]?.buildsOn];
  while (open.isNotEmpty) {
    final id = open.removeLast();
    if (id == otherId) return true;
    if (seen.add(id)) open.addAll(byId[id]?.buildsOn ?? const []);
  }
  return false;
}

/// Whether [topicId] may build on [otherId] without a loop.
bool canBuildOn(Iterable<Topic> topics, String topicId, String otherId) =>
    topicId != otherId && !buildsUpon(topics, otherId, topicId);

/// Adds or removes a prerequisite. Does nothing if that would make a loop.
void setPrerequisite(
  Repos repos,
  String topicId,
  Topic other, {
  required bool on,
}) {
  final repo = repos.of(RecordTypes.topic);
  final topic = repo.get(topicId);
  if (topic == null) return;
  if (on && !canBuildOn(repo.all(), topicId, other.id)) return;
  repo.save(
    topic.copyWith(
      buildsOn: [
        for (final id in topic.buildsOn)
          if (id != other.id) id,
        if (on) other.id,
      ],
    ),
    base: topic,
    message: on
        ? '"${topic.name}" now builds on "${other.name}"'
        : '"${topic.name}" no longer builds on "${other.name}"',
  );
}

Future<void> openPrerequisites(BuildContext context, Topic topic) =>
    showBorrdDialog<void>(
      context,
      title: 'What does it build on?',
      builder: (_) => PrerequisitePicker(topicId: topic.id),
    );

/// The other topics to tick. Each tick is saved at once.
class PrerequisitePicker extends ConsumerStatefulWidget {
  const PrerequisitePicker({super.key, required this.topicId});

  final String topicId;

  @override
  ConsumerState<PrerequisitePicker> createState() => _PrerequisitePickerState();
}

class _PrerequisitePickerState extends ConsumerState<PrerequisitePicker> {
  static const _shown = 30;

  /// Listed first. Taken once, so that rows do not jump when they are ticked.
  late final Set<String> _first = {
    ...?ref.read(topicRepoProvider).get(widget.topicId)?.buildsOn,
  };
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final topic = topics.byId(widget.topicId);
    if (topic == null) return const Empty('This topic was deleted.');
    final others = topics.where((other) => other.id != topic.id).toList();
    if (others.isEmpty) {
      return const Empty('There are no other topics yet.');
    }
    final found = others
        .where((other) => textMatches(other.name, _query))
        .toList();
    final list = [
      ...found.where((other) => _first.contains(other.id)),
      ...found.where((other) => !_first.contains(other.id)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Tick what you should know before "${topic.name}".'),
        const SizedBox(height: 10),
        if (others.length > 8)
          Field(
            label: 'Find a topic',
            child: TextInput(
              onChanged: (text) => setState(() => _query = text.trim()),
            ),
          ),
        if (list.isEmpty) const Empty('No topic has this name.'),
        for (final other in list.take(_shown))
          Builder(
            key: ValueKey(other.id),
            builder: (context) {
              final on = topic.buildsOn.contains(other.id);
              final allowed = on || canBuildOn(topics, topic.id, other.id);
              return CheckRow(
                value: on,
                text: other.name,
                sub: allowed ? null : 'It builds on this topic already',
                onChanged: allowed
                    ? (on) => setPrerequisite(
                        ref.read(reposProvider),
                        topic.id,
                        other,
                        on: on,
                      )
                    : null,
              );
            },
          ),
        MoreLine(list.length - _shown),
      ],
    );
  }
}
