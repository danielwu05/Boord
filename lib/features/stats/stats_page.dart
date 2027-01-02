import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../topics/mastery.dart';
import 'coming_reviews.dart';
import 'heat.dart';
import 'stats_data.dart';
import 'study_stats.dart';

/// How the user's memory and study time are doing.
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(statsProvider(_days));
    final nothing =
        stats.perDay.isEmpty && ref.watch(studySessionsProvider).isEmpty;
    const gap = SizedBox(height: 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Stats',
          actions: [
            Seg<int>(
              options: const [(7, '7 days'), (30, '30 days'), (365, 'Year')],
              value: _days,
              onChanged: (days) => setState(() => _days = days),
            ),
          ],
        ),
        if (nothing)
          const Block(
            child: Empty(
              'No reviews yet. Stats appear after your first few study '
              'sessions.',
            ),
          )
        else ...[
          _Numbers(stats, _days),
          gap,
          TwoCol(
            first: Block(title: 'Reviews per day', child: Heat(stats.perDay)),
            second: const Block(
              title: 'Coming reviews',
              child: ComingReviews(days: 30),
            ),
          ),
          gap,
          TwoCol(first: _Confidence(stats), second: const _Topics()),
          gap,
          TwoCol(first: _Answers(stats), second: _Hours(stats)),
        ],
      ],
    );
  }
}

class _Numbers extends ConsumerWidget {
  const _Numbers(this.stats, this.days);

  final StudyStats stats;
  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(settingsProvider.select((s) => s.targetRecall));
    final share = stats.retention.share;
    final numbers = [
      BigNumber(
        value: fmt(stats.reviews),
        exact: full(stats.reviews),
        label: stats.reviews == 1 ? 'review' : 'reviews',
      ),
      BigNumber(
        value: share == null ? '–' : '${(share * 100).round()}%',
        label: 'remembered · target ${(target * 100).round()}%',
      ),
      BigNumber(
        value: stats.minutes < 60
            ? '${stats.minutes} min'
            : '${full(stats.minutes ~/ 60)} h ${stats.minutes % 60} min',
        label: 'study time logged',
      ),
      BigNumber(
        value: switch (stats.secondsPerCard) {
          final s? => '${s.toStringAsFixed(1)} s',
          null => '–',
        },
        label: 'per card, on average',
      ),
      BigNumber(
        value: full(stats.streak),
        label:
            '${stats.streak == 1 ? 'day' : 'days'} in a row · '
            'best ${full(stats.longest)}',
      ),
      BigNumber(
        value: full(stats.struggling),
        label:
            '${stats.struggling == 1 ? 'card' : 'cards'} forgotten '
            '${StudyStats.struggles} times or more',
      ),
    ];
    final columns = ScreenSize.of(context) == ScreenSize.phone ? 2 : 3;
    return Block(
      title: days == 365 ? 'The last year' : 'The last $days days',
      child: Column(
        spacing: 12,
        children: [
          for (var i = 0; i < numbers.length; i += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                for (final number in numbers.skip(i).take(columns))
                  Expanded(child: number),
              ],
            ),
        ],
      ),
    );
  }
}

TextStyle _quiet(BuildContext context) =>
    body(context, size: 13.6, color: BorrdTheme.of(context).mute);

const _sure = {95: 'Sure', 75: 'Fairly sure', 50: 'Unsure', 25: 'Guessing'};

class _Confidence extends StatelessWidget {
  const _Confidence(this.stats);

  final StudyStats stats;

  @override
  Widget build(BuildContext context) {
    final known = [
      for (final MapEntry(key: percent, value: name) in _sure.entries)
        if (stats.byConfidence[percent] case final hits?) (percent, name, hits),
    ];
    return Block(
      title: 'Confidence and results',
      child: known.isEmpty
          ? const Empty(
              'Say how sure you are before you see an answer, and this shows '
              'whether you were right.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (percent, name, hits) in known)
                  BarRow(
                    text: name,
                    value: hits.share!,
                    mark: percent / 100,
                    note: '${full(hits.right)} of ${full(hits.asked)}',
                  ),
                const SizedBox(height: 6),
                Text(
                  'The bar is how often you were right. The line is how often '
                  'you would be if your confidence matched.',
                  style: _quiet(context),
                ),
              ],
            ),
    );
  }
}

/// The topics that are remembered worst.
class _Topics extends ConsumerStatefulWidget {
  const _Topics();

  @override
  ConsumerState<_Topics> createState() => _TopicsState();
}

class _TopicsState extends ConsumerState<_Topics> {
  static const _few = 6;
  int _shown = _few;

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(settingsProvider.select((s) => s.targetRecall));
    final known = [
      for (final topic in ref.watch(topicsProvider))
        if (ref.watch(masteryProvider(topic.id)) case final recall?)
          (topic, recall),
    ]..sort((a, b) => a.$2 - b.$2);
    return Block(
      title: 'Recall by topic',
      child: known.isEmpty
          ? const Empty('No topic was reviewed yet.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (Topic topic, int recall) in known.take(_shown))
                  Pressable(
                    key: ValueKey(topic.id),
                    onTap: () => goTo(context, 'topics', args: topic),
                    builder: (_, _) => BarRow(
                      text: topic.name,
                      value: recall / 100,
                      mark: target,
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  'What you would remember now, worst first. The line is your '
                  'target.',
                  style: _quiet(context),
                ),
                if (known.length > _shown)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Btn(
                        'Show more',
                        small: true,
                        onPressed: () => setState(() => _shown += 20),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Answers extends StatelessWidget {
  const _Answers(this.stats);

  final StudyStats stats;

  static const _names = {1: 'Again', 2: 'Hard', 3: 'Good', 4: 'Easy'};

  @override
  Widget build(BuildContext context) => Block(
    title: 'How you answer',
    child: stats.reviews == 0
        ? const Empty('No reviews in this time.')
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final MapEntry(key: grade, value: name) in _names.entries)
                BarRow(
                  text: name,
                  value: stats.grades[grade]! / stats.reviews,
                  note: full(stats.grades[grade]!),
                ),
            ],
          ),
  );
}

class _Hours extends ConsumerWidget {
  const _Hours(this.stats);

  final StudyStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    String hour(int h) =>
        formatTime(DateTime(2000, 1, 1, h % 24), time24: time24);
    final best = stats.bestHour;
    return Block(
      title: 'Best time to study',
      child: best == null
          ? const Empty(
              'This needs at least ${StudyStats.enoughForHour} reviews in two '
              'different hours.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Bars(
                  values: [
                    for (final hits in stats.byHour)
                      hits.asked < StudyStats.enoughForHour
                          ? 0
                          : (hits.share! * 100).round(),
                  ],
                  start: best,
                  unit: '%',
                  label: 'Recall by hour of the day',
                  ends: (hour(0), hour(23)),
                  describe: (h) {
                    final hits = stats.byHour[h];
                    return '${hour(h)}: ${hits.asked < StudyStats.enoughForHour ? 'too few reviews' : '${(hits.share! * 100).round()}% of ${full(hits.asked)}'}';
                  },
                ),
                Text(
                  'You remember most from about ${hour(best)}.',
                  style: _quiet(context),
                ),
              ],
            ),
    );
  }
}
