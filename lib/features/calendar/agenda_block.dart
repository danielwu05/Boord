import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_text.dart';
import 'day_plan.dart';

/// Today's timeline, for the Today page.
class AgendaBlock extends ConsumerStatefulWidget {
  const AgendaBlock({super.key});

  @override
  ConsumerState<AgendaBlock> createState() => _AgendaBlockState();
}

class _AgendaBlockState extends ConsumerState<AgendaBlock> {
  static const _most = 5;

  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Builds again once [end] has passed, which is after [now]. Looks at the
  /// clock at least once a minute, since timers stand still while the device
  /// sleeps.
  void _wait(DateTime end, DateTime now) {
    final time = end.difference(now);
    const most = Duration(minutes: 1);
    _timer = Timer(
      time < most ? time + const Duration(milliseconds: 1) : most,
      () {
        final now = ref.read(clockProvider).now();
        end.isAfter(now) ? _wait(end, now) : setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final plan = ref.watch(dayPlanProvider(today));
    final settings = ref.watch(
      settingsProvider.select((s) => (order: s.dateFormat, time24: s.time24)),
    );
    final now = ref.watch(clockProvider).now();
    final all = plan.withoutUsedWindows;
    // What is over makes room first.
    var over = all.length - _most;
    final shown = [
      for (final item in all)
        if (over <= 0 || item.end.isAfter(now) || over-- <= 0) item,
    ].take(_most).toList();
    _timer?.cancel();
    final ends = [
      for (final item in shown)
        if (item.end.isAfter(now)) item.end,
    ];
    // Only then something else takes the place of what is over.
    if (all.length > shown.length && ends.isNotEmpty) {
      _wait(ends.reduce((a, b) => a.isBefore(b) ? a : b), now);
    }
    final note = _note(plan);
    String time(PlanItem item) =>
        itemTime(item, today, time24: settings.time24);
    return Block(
      title: 'Today · ${formatShortDay(today, settings.order)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in shown)
            ListRow(
              leading: ColumnText(time(item), among: shown.map(time)),
              text: switch (item) {
                PlannedReview(part: 0) =>
                  'Review session · ${fmt(plan.reviewCount)} '
                      '${plan.reviewCount == 1 ? 'item' : 'items'}',
                PlannedReview() => 'Review session, continued',
                _ => itemName(item),
              },
              trailing: item is PlannedReview
                  ? const ChipLabel('auto', accent: true)
                  : null,
              onTap: () => switch (item) {
                PlannedEvent(:final event) => goTo(
                  context,
                  'calendar',
                  args: event,
                ),
                PlannedBlock() => goTo(context, 'schedule'),
                PlannedReview() => goTo(context, 'review'),
              },
            ),
          if (all.isEmpty) const Empty('No events today.'),
          MoreLine(all.length - shown.length),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                note,
                style: body(
                  context,
                  size: 13.6,
                  color: BorrdTheme.of(context).mute,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Open calendar',
                small: true,
                onPressed: () => goTo(context, 'calendar'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _note(DayPlan plan) {
    if (plan.reviewCount == 0) return null;
    final placed = plan.items.whereType<PlannedReview>();
    if (placed.isEmpty) return "There is no room for today's reviews.";
    if (plan.unplacedMinutes > 0) {
      return "${full(plan.unplacedMinutes)} min of today's reviews do not fit.";
    }
    final first = placed.first;
    final inWindow = plan.items.any(
      (item) =>
          item is PlannedBlock &&
          item.block.reviews == BlockReviews.window &&
          !item.start.isAfter(first.start) &&
          item.end.isAfter(first.start),
    );
    return "The scheduler put today's reviews in your "
        '${inWindow ? 'review window' : 'first free slot'}.';
  }
}
