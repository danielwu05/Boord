import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/module.dart' show textMatches;
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'map_graph.dart';
import 'map_layout.dart';
import 'mastery.dart';
import 'prerequisites.dart';
import 'topic_detail.dart' show MasteryBar;

/// Which topics build on which.
class TopicMapPage extends ConsumerStatefulWidget {
  const TopicMapPage({super.key});

  @override
  ConsumerState<TopicMapPage> createState() => _TopicMapPageState();
}

class _TopicMapPageState extends ConsumerState<TopicMapPage> {
  final _details = GlobalKey();
  String? _chosen;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _chosen = argsOf<Topic>(context)?.id;
  }

  void _choose(String id) {
    setState(() => _chosen = id);
    if (!ScreenSize.of(context).isNarrow) return;
    // The details are below the map there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final details = _details.currentContext;
      if (details == null || !details.mounted) return;
      Scrollable.ensureVisible(
        details,
        alignment: 1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final layout = MapLayout.of(topics);
    final chosen =
        topics.byId(_chosen) ?? topics.byId(layout.rows.firstOrNull?.first);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Topic map',
          sub: 'Which topics build on which',
          actions: [
            if (topics.length > 1)
              Btn(
                'Link topics',
                icon: Icons.add,
                primary: true,
                onPressed: () => _link(context),
              ),
          ],
        ),
        if (layout.rows.isEmpty)
          Block(
            child: Empty(
              topics.length < 2
                  ? 'The map shows how your topics build on each other. Add '
                        'at least two topics first.'
                  : 'No topic is linked yet. Link those that depend on each '
                        'other, and they appear here.',
            ),
          )
        else
          TwoCol(
            firstOnTopWhenNarrow: false,
            first: KeyedSubtree(
              key: _details,
              child: _Details(chosen!, onChoose: _choose),
            ),
            second: Block(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  MapGraph(
                    layout: layout,
                    chosen: chosen.id,
                    onChoose: _choose,
                  ),
                  Text(
                    'A line leads from a topic to those that build on it. '
                    'Topics in a dashed box have a recall below $weakRecall%.',
                    style: quiet,
                  ),
                ],
              ),
            ),
          ),
        if (layout.alone.isNotEmpty) ...[
          const SizedBox(height: 16),
          _Alone([for (final id in layout.alone) ?topics.byId(id)]),
        ],
      ],
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details(this.topic, {required this.onChoose});

  final Topic topic;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(topicsProvider);
    final bases = [for (final id in topic.buildsOn.toSet()) ?topics.byId(id)];
    final leads = [
      for (final other in topics)
        if (other.buildsOn.contains(topic.id)) other,
    ];
    final weak = [
      for (final base in bases)
        if (ref.watch(masteryProvider(base.id)) case final recall?
            when recall < weakRecall)
          '"${base.name}"',
    ];
    final bold = body(context, size: 14.4, weight: FontWeight.w700);
    Widget list(List<Topic> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final other in list)
          ListRow(
            key: ValueKey(other.id),
            text: other.name,
            trailing: MasteryBar(other.id),
            onTap: () => onChoose(other.id),
          ),
      ],
    );
    return Block(
      title: topic.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: DefaultTextStyle.merge(
              style: body(
                context,
                size: 13.6,
                color: BorrdTheme.of(context).mute,
              ),
              child: MasteryBar(topic.id),
            ),
          ),
          if (weak.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                'Review ${weak.join(' and ')} first. This topic builds on '
                '${weak.length == 1 ? 'it' : 'them'}.',
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          SideRow(
            minMain: minRowText(context),
            main: Text('Builds on', style: bold),
            trailing: Btn(
              'Change',
              small: true,
              onPressed: () => openPrerequisites(context, topic),
            ),
          ),
          if (bases.isEmpty)
            const Empty('Nothing. This is a starting topic.')
          else
            list(bases),
          Text('Leads to', style: bold),
          if (leads.isEmpty) const Empty('Nothing yet.') else list(leads),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                'Review',
                primary: true,
                small: true,
                onPressed: () => goTo(context, 'review', args: [topic]),
              ),
              Btn(
                'Log a session',
                small: true,
                onPressed: () => goTo(context, 'log', args: topic),
              ),
              Btn(
                'Open topic',
                small: true,
                onPressed: () => goTo(context, 'topics', args: topic),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Alone extends StatefulWidget {
  const _Alone(this.topics);

  final List<Topic> topics;

  @override
  State<_Alone> createState() => _AloneState();
}

class _AloneState extends State<_Alone> {
  int _shown = 8;

  @override
  Widget build(BuildContext context) {
    final hidden = widget.topics.length - _shown;
    return Block(
      title: 'Not linked yet',
      trailing: Text(full(widget.topics.length)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final topic in widget.topics.take(_shown))
                ListRow(
                  key: ValueKey(topic.id),
                  text: topic.name,
                  trailing: Btn(
                    'Link',
                    small: true,
                    onPressed: () => openPrerequisites(context, topic),
                  ),
                ),
            ],
          ),
          if (hidden > 0) ...[
            MoreLine(hidden),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Show more',
                small: true,
                onPressed: () => setState(() => _shown += 30),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Asks for a topic, and then for those it builds on.
Future<void> _link(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Link topics',
  builder: (_) => const _LinkForm(),
);

class _LinkForm extends ConsumerStatefulWidget {
  const _LinkForm();

  @override
  ConsumerState<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends ConsumerState<_LinkForm> {
  static const _shown = 30;
  String _query = '';
  Topic? _topic;

  @override
  Widget build(BuildContext context) {
    final topic = _topic;
    if (topic != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Another topic',
              icon: Icons.arrow_back,
              small: true,
              onPressed: () => setState(() => _topic = null),
            ),
          ),
          PrerequisitePicker(topicId: topic.id),
        ],
      );
    }
    final topics = ref.watch(topicsProvider);
    final found = topics
        .where((topic) => textMatches(topic.name, _query))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Which topic builds on others?'),
        const SizedBox(height: 10),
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
            onTap: () => setState(() => _topic = topic),
          ),
        MoreLine(found.length - _shown),
      ],
    );
  }
}
