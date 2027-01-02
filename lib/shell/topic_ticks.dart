import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'text_match.dart';

/// The topics to tick in a form, with a search box when there are many.
class TopicTicks extends ConsumerStatefulWidget {
  const TopicTicks({
    super.key,
    required this.label,
    required this.values,
    required this.onChanged,
  });

  final String label;

  /// Ids of the ticked topics.
  final Set<String> values;
  final ValueChanged<Set<String>> onChanged;

  @override
  ConsumerState<TopicTicks> createState() => _TopicTicksState();
}

class _TopicTicksState extends ConsumerState<TopicTicks> {
  static const _step = 12;

  /// Listed first. Taken once, so that rows do not jump when they are ticked.
  late final Set<String> _first = {...widget.values};
  String _query = '';
  int _shown = _step;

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
    final list = [
      ...found.where((topic) => _first.contains(topic.id)),
      ...found.where((topic) => !_first.contains(topic.id)),
    ];
    final ticked = topics.where((t) => widget.values.contains(t.id)).length;
    final all = ticked == topics.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SideRow(
          minMain: minRowText(context),
          main: Text(
            '${widget.label} · ${full(ticked)} of ${full(topics.length)}',
            style: body(context, size: 14.4),
          ),
          trailing: Btn(
            all ? 'None' : 'All',
            small: true,
            onPressed: () => widget.onChanged(
              all ? {} : {for (final topic in topics) topic.id},
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (topics.length > _step) ...[
          TextInput(
            hint: 'Find a topic',
            onChanged: (text) => setState(() => _query = text.trim()),
          ),
          const SizedBox(height: 4),
        ],
        if (list.isEmpty) const Empty('No topic has this name.'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final topic in list.take(_shown))
              CheckRow(
                key: ValueKey(topic.id),
                value: widget.values.contains(topic.id),
                text: topic.name,
                onChanged: (on) => widget.onChanged(
                  on
                      ? {...widget.values, topic.id}
                      : widget.values.difference({topic.id}),
                ),
              ),
          ],
        ),
        if (list.length > _shown) ...[
          MoreLine(list.length - _shown),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Show more',
              small: true,
              onPressed: () => setState(() => _shown += 50),
            ),
          ),
        ],
      ],
    );
  }
}
