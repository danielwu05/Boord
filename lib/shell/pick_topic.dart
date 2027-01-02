import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../ui/ui.dart';
import 'module.dart' show textMatches;

/// Lets the user pick one of their topics. Null when they closed it.
Future<Topic?> pickTopic(BuildContext context) => showBorrdDialog<Topic>(
  context,
  title: 'Choose a topic',
  builder: (_) => const _TopicList(),
);

class _TopicList extends ConsumerStatefulWidget {
  const _TopicList();

  @override
  ConsumerState<_TopicList> createState() => _TopicListState();
}

class _TopicListState extends ConsumerState<_TopicList> {
  static const _shown = 30;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    if (topics.isEmpty) {
      return const Empty(
        'No topics yet. They appear when you log a session or add cards.',
      );
    }
    final found = topics
        .where((topic) => textMatches(topic.name, _query))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (topics.length > 8)
          Field(
            label: 'Find a topic',
            child: TextInput(
              onChanged: (text) => setState(() => _query = text.trim()),
            ),
          ),
        if (found.isEmpty) const Empty('No topic has this name.'),
        for (final topic in found.take(_shown))
          ListRow(
            key: ValueKey(topic.id),
            text: topic.name,
            onTap: () => Navigator.pop(context, topic),
          ),
        MoreLine(found.length - _shown),
      ],
    );
  }
}
