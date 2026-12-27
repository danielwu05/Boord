import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/tags.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_size.dart';
import 'calendar_text.dart';
import 'day_plan.dart';
import 'plan_chips.dart';

/// The month around [day]. Every day opens on tap.
class MonthView extends ConsumerWidget {
  const MonthView({
    super.key,
    required this.day,
    required this.off,
    required this.onDay,
  });

  final Day day;
  final Set<Object> off;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final first = startOfWeek(Day(day.year, day.month, 1), weekStart);
    final last = Day(day.year, day.month + 1, 0);
    final weeks = last.diff(first) ~/ 7 + 1;
    final gap = ScreenSize.of(context) == ScreenSize.phone ? 4.0 : 6.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        if (off.isNotEmpty)
          _NothingMatches([
            for (var i = 0; i < weeks * 7; i++) first.addDays(i),
          ], off),
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    weekdayName(first.addDays(i)),
                    textAlign: TextAlign.center,
                    style: body(context, size: 12, color: tokens.mute),
                  ),
                ),
            ],
          ),
        ),
        for (var week = 0; week < weeks; week++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: _DayCell(
                      day: first.addDays(week * 7 + i),
                      month: day.month,
                      off: off,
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

/// Says so when the filters leave nothing of all [days] together.
class _NothingMatches extends ConsumerWidget {
  const _NothingMatches(this.days, this.off);

  final List<Day> days;
  final Set<Object> off;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = [for (final day in days) ref.watch(dayPlanProvider(day))];
    return plans.any((plan) => hidesAll(plan, off)) &&
            !plans.any((plan) => showsAny(plan, off))
        ? const Empty(nothingMatches)
        : const SizedBox.shrink();
  }
}

class _DayCell extends ConsumerWidget {
  const _DayCell({
    required this.day,
    required this.month,
    required this.off,
    required this.onDay,
  });

  final Day day;
  final int month;
  final Set<Object> off;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final plan = ref.watch(dayPlanProvider(day));
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final isToday = day == ref.watch(todayProvider);
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    final items = [
      for (final item in shownItems(plan, off))
        if (item is! PlannedReview) item,
    ];
    final hasReviews = plan.reviewCount > 0 && !off.contains(Category.review);
    final width = max(1.0, tokens.borderWidth);
    final size = ref.watch(calendarSizeProvider) / 100;
    final named = max(2, (2 * size).ceil());

    final reviewColor = watchCategoryColor(ref, Category.review);
    Widget line(
      String text,
      Color color, {
      bool review = false,
      bool weekly = false,
    }) => Framed(
      color: color.withValues(alpha: weekly ? 0.2 : 0.14),
      borderColor: weekly ? tokens.line : color,
      borderWidth: 1,
      dashed: review,
      radius: min(tokens.r2, 8),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: OpensInFull(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: body(context, size: 11.5),
        ),
      ),
    );

    final number = Text(
      '${day.date}',
      style: display(context, weight: FontWeight.w700),
    );
    final count = items.isEmpty ? null : cap(items.length);
    return Pressable(
      onTap: () => onDay(day),
      label: [
        formatLongDay(day, order),
        items.length == 1 ? '1 item' : '${items.length} items',
        if (hasReviews) reviews(plan.reviewCount),
      ].join(', '),
      radius: tokens.r3,
      builder: (_, active) => Opacity(
        opacity: day.month == month ? 1 : 0.45,
        child: Framed(
          color: active ? tokens.fill2 : tokens.card,
          borderColor: isToday ? tokens.ink : tokens.line,
          borderWidth: isToday ? width + 1 : width,
          radius: tokens.r3,
          padding: EdgeInsets.all((phone ? 3 : 6) - (isToday ? 1 : 0)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: phone ? max(44, 44 * size) : 88 * size,
            ),
            child: phone
                ? Column(
                    children: [
                      number,
                      if (count != null)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            count,
                            style: body(context, size: 12, color: tokens.mute),
                          ),
                        ),
                      if (hasReviews) Dot(color: reviewColor, size: 8),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      number,
                      if (hasReviews)
                        line('Reviews', reviewColor, review: true),
                      for (final item in items.take(named))
                        line(
                          itemName(item),
                          watchCategoryColor(ref, item.category),
                          weekly: item is PlannedBlock,
                        ),
                      if (items.length > named)
                        Text(
                          '+ ${full(items.length - named)}',
                          style: body(context, size: 12, color: tokens.mute),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
