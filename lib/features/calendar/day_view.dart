import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_size.dart';
import 'calendar_text.dart';
import 'day_plan.dart';
import 'plan_chips.dart';

/// A day by the hour. An empty hour adds an event.
class DayView extends ConsumerWidget {
  const DayView({
    super.key,
    required this.day,
    required this.off,
    required this.onEvent,
    required this.onAdd,
  });

  final Day day;
  final Set<Category> off;
  final ValueChanged<CalEvent> onEvent;
  final ValueChanged<DateTime> onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(dayPlanProvider(day));
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final items = shownItems(plan, off);
    final above = [
      for (final item in items)
        if (hasNoSlot(item, day)) item,
    ];
    final byHour = <int, List<PlanItem>>{};
    for (final item in items) {
      if (!hasNoSlot(item, day)) (byHour[item.start.hour] ??= []).add(item);
    }
    final first = byHour.keys.fold(7, min), last = byHour.keys.fold(22, max);
    Widget chips(List<PlanItem> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        for (final item in items)
          PlanChip(
            key: itemKey(item),
            item: item,
            plan: plan,
            onEvent: onEvent,
            range: true,
          ),
      ],
    );
    final unplaced = hasUnplacedOnly(plan, off);
    return Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unplaced || above.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  if (unplaced)
                    ReviewChip.unplaced(plan, key: const ValueKey('unplaced')),
                  chips(above),
                ],
              ),
            ),
          if (hidesAll(plan, off)) const Empty(nothingMatches),
          for (var hour = first; hour <= last; hour++)
            _Slot(
              key: ValueKey(hour),
              // A day without clock changes gives every hour its usual name.
              time: formatTime(DateTime(2000, 1, 1, hour), time24: time24),
              onAdd: () => onAdd(day.at(hour)),
              child: byHour[hour] == null ? null : chips(byHour[hour]!),
            ),
        ],
      ),
    );
  }
}

class _Slot extends ConsumerWidget {
  const _Slot({super.key, required this.time, required this.onAdd, this.child});

  final String time;
  final VoidCallback onAdd;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final size = ref.watch(calendarSizeProvider) / 100;
    final width = MediaQuery.textScalerOf(context).scale(66);
    Widget button(Widget Function(bool active) content) => Pressable(
      onTap: onAdd,
      label: 'Add an event at $time',
      radius: tokens.r1,
      ringInside: true,
      minSize: max(36, 44 * size),
      builder: (_, active) => ColoredBox(
        color: active ? tokens.fill : const Color(0x00000000),
        child: content(active),
      ),
    );
    final label = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(time, style: body(context, size: 13.6, color: tokens.mute)),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: child == null
          ? button(
              (active) => Row(
                children: [
                  SizedBox(width: width, child: label),
                  const Spacer(),
                  if (active) Icon(Icons.add, size: 18, color: tokens.mute),
                ],
              ),
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: width, child: button((_) => label)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: child,
                  ),
                ),
              ],
            ),
    );
  }
}
