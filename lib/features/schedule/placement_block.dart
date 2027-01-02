import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../calendar/day_plan.dart';

/// How the scheduler finds time for reviews.
class PlacementBlock extends ConsumerStatefulWidget {
  const PlacementBlock({super.key});

  @override
  ConsumerState<PlacementBlock> createState() => _PlacementBlockState();
}

class _PlacementBlockState extends ConsumerState<PlacementBlock> {
  /// The switch that could not be saved, and why.
  ({String text, String problem})? _failed;

  void _save(String text, bool on, Settings Function(Settings) change) {
    ({String text, String problem})? failed;
    try {
      final settings = ref.read(settingsProvider);
      ref
          .read(settingsRepoProvider)
          .save(
            change(settings),
            base: settings,
            message: 'Turned ${on ? 'on' : 'off'} "$text"',
          );
    } catch (e) {
      failed = (text: text, problem: 'This could not be saved. $e');
    }
    setState(() => _failed = failed);
  }

  @override
  Widget build(BuildContext context) {
    final (windows, free, protect) = ref.watch(
      settingsProvider.select(
        (s) => (s.useWindows, s.useFreeTime, s.protectBusy),
      ),
    );
    final hours = ref
        .watch(scheduleBlocksProvider)
        .where((b) => b.reviews == BlockReviews.window)
        .fold(0, (sum, b) => sum + b.length);
    final (:due, :left) = ref.watch(
      dayPlanProvider(ref.watch(todayProvider))
          .select((p) => (due: p.reviewCount, left: p.unplacedMinutes)),
    );

    Widget toggle(
      String text,
      bool value,
      Settings Function(Settings settings, bool on) change,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckRow(
          value: value,
          text: text,
          onChanged: (on) => _save(text, on, (s) => change(s, on)),
        ),
        if (_failed case (text: final failed, :final problem)
            when failed == text)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );

    return Block(
      title: 'How reviews fit in',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toggle(
            'Place reviews in review windows first',
            windows,
            (s, on) => s.copyWith(useWindows: on),
          ),
          toggle(
            'Use free time when the windows are full',
            free,
            (s, on) => s.copyWith(useFreeTime: on),
          ),
          toggle(
            'Leave blocks marked "Keep free" alone',
            protect,
            (s, on) => s.copyWith(protectBusy: on),
          ),
          const SizedBox(height: 10),
          Text(
            [
              '${full(hours)} h of review windows a week',
              '${full(due)} ${due == 1 ? 'review' : 'reviews'} due today',
              if (!windows && !free)
                'nothing is placed while both kinds of time are off'
              else if (left > 0)
                '${full(left)} min do not fit today',
            ].join(' · '),
            style: body(
              context,
              size: 13.6,
              color: BorrdTheme.of(context).mute,
            ),
          ),
        ],
      ),
    );
  }
}
