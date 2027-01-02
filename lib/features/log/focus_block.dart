import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/app_message.dart';
import '../../shell/module.dart' show textMatches;
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'focus_state.dart';

/// Rounds of focus with breaks. Finished rounds go to the study log.
class FocusBlock extends ConsumerStatefulWidget {
  const FocusBlock({super.key});

  @override
  ConsumerState<FocusBlock> createState() => _FocusBlockState();
}

class _FocusBlockState extends ConsumerState<FocusBlock> {
  Timer? _second;

  @override
  void dispose() {
    _second?.cancel();
    super.dispose();
  }

  /// Draws the time again each second while it runs.
  void _follow(bool running) {
    if (running == (_second != null)) return;
    _second?.cancel();
    _second = running
        ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}))
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(focusProvider);
    final timer = ref.read(focusProvider.notifier);
    _follow(state.isRunning);
    final left = state.remaining(ref.watch(clockProvider).now());
    // Rounded up, so that it ends at 0:00 and not a second early.
    final seconds = (left.inMilliseconds / 1000).ceil();
    final time =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
    final topic = ref.watch(topicsProvider).byId(state.topicId);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    void act(void Function() action) {
      ref.read(appMessageProvider.notifier).clear(focusProvider);
      action();
    }

    return Block(
      title: 'Focus timer',
      trailing: Text('Round ${state.round} of $focusRounds'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Semantics(
            label: '${state.isBreak ? 'Break' : 'Focus'}, $time left',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    time,
                    style:
                        display(
                          context,
                          size: 44,
                          weight: FontWeight.w700,
                          color: state.isBreak
                              ? BorrdTheme.of(context).ink
                              : BorrdTheme.of(context).accent,
                        ).copyWith(
                          height: 1.1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
                Text(
                  state.isBreak
                      ? state.round == focusRounds
                            ? 'long break'
                            : 'break'
                      : 'focus',
                  style: quiet,
                ),
              ],
            ),
          ),
          ExcludeSemantics(
            child: ProgressBar(
              1 - left.inMilliseconds / state.length.inMilliseconds,
              accent: !state.isBreak,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                state.isRunning
                    ? 'Pause'
                    : state.left != null
                    ? 'Go on'
                    : state.isBreak
                    ? 'Start break'
                    : 'Start',
                primary: true,
                onPressed: () =>
                    act(state.isRunning ? timer.pause : timer.start),
              ),
              if (state.isBreak)
                Btn('Skip break', onPressed: () => act(timer.skip)),
              if (state.hasBegun || state.round > 1)
                Btn('Start over', onPressed: () => act(timer.reset)),
            ],
          ),
          if (!state.hasBegun && state.round == 1 && !state.isBreak)
            Seg<int>(
              options: const [(25, '25 + 5 min'), (50, '50 + 10 min')],
              value: state.focusMinutes,
              onChanged: timer.setLength,
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListRow(
                text: topic == null ? 'No topic chosen' : topic.name,
                sub: switch ((topic, state.unsaved)) {
                  (null, 0) => 'Choose one to save finished rounds to the log',
                  (null, final n) => '$n min done. Choose a topic to save them',
                  _ => 'Finished rounds are saved to the study log',
                },
                trailing: Btn(
                  topic == null ? 'Choose' : 'Change',
                  small: true,
                  onPressed: () async {
                    final picked = await pickTopic(context);
                    if (picked != null) timer.setTopic(picked.id);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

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
