import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../calendar/day_plan.dart';

/// How the scheduler finds time for reviews.
class PlacementBlock extends ConsumerWidget {
  const PlacementBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (windows, free, protect) = ref.watch(
      settingsProvider.select(
        (s) => (s.useWindows, s.useFreeTime, s.protectBusy),
      ),
    );
    final hours = ref
        .watch(scheduleBlocksProvider)
        .where((b) => b.category == Category.review)
        .fold(0, (sum, b) => sum + b.length);
    final (:due, :left) = ref.watch(
      dayPlanProvider(ref.watch(todayProvider))
          .select((p) => (due: p.reviewCount, left: p.unplacedMinutes)),
    );

    Widget toggle(
      String text,
      bool value,
      Settings Function(Settings settings, bool on) change,
    ) => CheckRow(
      value: value,
      text: text,
      onChanged: (on) {
        final settings = ref.read(settingsProvider);
        ref
            .read(settingsRepoProvider)
            .save(
              change(settings, on),
              base: settings,
              message: 'Turned ${on ? 'on' : 'off'} "$text"',
            );
      },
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
            'Keep classes and personal blocks free',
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
