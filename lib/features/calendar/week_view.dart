import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../shell/tags.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_size.dart';
import 'calendar_text.dart';
import 'day_plan.dart';
import 'plan_chips.dart';

/// Seven days side by side, or in two rows on a tablet.
class WeekView extends StatelessWidget {
  const WeekView({
    super.key,
    required this.first,
    required this.off,
    required this.onEvent,
    required this.onDay,
  });

  final Day first;
  final Set<String> off;
  final ValueChanged<CalEvent> onEvent;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context) {
    final columns = ScreenSize.of(context).isNarrow ? 4 : 7;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (var from = 0; from < 7; from += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (var i = from; i < from + columns; i++)
                  Expanded(
                    child: i >= 7
                        ? const SizedBox()
                        : _DayCard(
                            key: ValueKey(first.addDays(i)),
                            day: first.addDays(i),
                            off: off,
                            onEvent: onEvent,
                            onDay: onDay,
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DayCard extends ConsumerWidget {
  const _DayCard({
    super.key,
    required this.day,
    required this.off,
    required this.onEvent,
    required this.onDay,
  });

  final Day day;
  final Set<String> off;
  final ValueChanged<CalEvent> onEvent;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final plan = ref.watch(dayPlanProvider(day));
    final isToday = day == ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final width = max(1.0, tokens.borderWidth);
    final size = ref.watch(calendarSizeProvider) / 100;
    return Framed(
      color: tokens.card,
      borderColor: isToday ? tokens.ink : tokens.line,
      borderWidth: isToday ? width + 1 : width,
      radius: tokens.r3,
      padding: EdgeInsets.all(isToday ? 7 : 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 160 * size),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Pressable(
              onTap: () => onDay(day),
              label: 'Open ${formatLongDay(day, order)}',
              radius: tokens.r1,
              builder: (_, active) => ColoredBox(
                color: active ? tokens.fill2 : const Color(0x00000000),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${weekdayName(day)} ${day.date}',
                    style: display(context, weight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            DayChips(plan: plan, off: off, onEvent: onEvent),
          ],
        ),
      ),
    );
  }
}

/// Seven days as a list, for phones.
class AgendaView extends StatelessWidget {
  const AgendaView({
    super.key,
    required this.first,
    required this.off,
    required this.onEvent,
    required this.onDay,
  });

  final Day first;
  final Set<String> off;
  final ValueChanged<CalEvent> onEvent;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      for (var i = 0; i < 7; i++)
        _AgendaDay(
          key: ValueKey(first.addDays(i)),
          day: first.addDays(i),
          off: off,
          onEvent: onEvent,
          onDay: onDay,
        ),
    ],
  );
}

class _AgendaDay extends ConsumerWidget {
  const _AgendaDay({
    super.key,
    required this.day,
    required this.off,
    required this.onEvent,
    required this.onDay,
  });

  final Day day;
  final Set<String> off;
  final ValueChanged<CalEvent> onEvent;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(dayPlanProvider(day));
    final settings = ref.watch(
      settingsProvider.select((s) => (order: s.dateFormat, time24: s.time24)),
    );
    final today = ref.watch(todayProvider);
    final items = shownItems(plan, off);
    final tags = ref.watch(tagsProvider);
    final unplaced = hasUnplacedOnly(plan);
    final name = formatShortDay(day, settings.order);
    String time(PlanItem item) => itemTime(item, day, time24: settings.time24);
    final times = [
      for (final item in items)
        if (item is! PlannedReview) time(item),
    ];
    Widget review(Widget chip) =>
        Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: chip);
    return Block(
      title: day == today ? 'Today · $name' : name,
      trailing: IconBtn(
        Icons.chevron_right,
        small: true,
        label: 'Open ${formatLongDay(day, settings.order)}',
        onPressed: () => onDay(day),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unplaced)
            review(ReviewChip.unplaced(plan, key: const ValueKey('unplaced'))),
          for (final item in items)
            if (item is PlannedReview)
              KeyedSubtree(
                key: itemKey(item),
                child: review(
                  PlanChip(item: item, plan: plan, onEvent: onEvent),
                ),
              )
            else
              ListRow(
                key: itemKey(item),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Dot(
                      color: item is PlannedReview
                          ? BorrdTheme.of(context).accent
                          : colorOfTags(context, item.tags, tags),
                      size: 10,
                    ),
                    Flexible(child: ColumnText(time(item), among: times)),
                  ],
                ),
                text: itemName(item),
                trailing: item is PlannedBlock
                    ? const ChipLabel('weekly')
                    : item.tags.any((id) => tags.byId(id) != null)
                    ? TagDots(ids: item.tags, tags: tags)
                    : null,
                onTap: () => switch (item) {
                  PlannedEvent(:final event) => onEvent(event),
                  _ => goTo(context, 'schedule'),
                },
              ),
          if (hidesAll(plan, off))
            const Empty(nothingMatches)
          else if (items.isEmpty && !unplaced)
            const Empty('Free day'),
        ],
      ),
    );
  }
}
