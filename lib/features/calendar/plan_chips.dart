import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../shell/tags.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_text.dart';
import 'day_plan.dart';

/// One item of a day: solid for events, filled for weekly blocks and dashed for
/// reviews.
class PlanChip extends ConsumerWidget {
  const PlanChip({
    super.key,
    required this.item,
    required this.plan,
    required this.onEvent,
    this.range = false,
  });

  final PlanItem item;
  final DayPlan plan;
  final ValueChanged<CalEvent> onEvent;

  /// Shows the end too.
  final bool range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final time = itemTime(item, plan.day, time24: time24, range: range);
    final text = '$time ${itemName(item)}';
    final all = ref.watch(tagsProvider);
    final tags = [
      for (final id in item.tags)
        if (all.byId(id) != null) id,
    ];
    final color = colorOfTags(context, item.tags, all);
    return switch (item) {
      PlannedEvent(:final event) => EventChip(
        text: text,
        color: color,
        tags: tags.isEmpty
            ? null
            : range
            ? OpensInFull(
                child: TagChips(ids: tags, tags: all),
              )
            : TagDots(ids: tags, tags: all),
        onTap: () => onEvent(event),
      ),
      PlannedBlock() => WeeklyChip(
        text: text,
        color: color,
        onTap: () => goTo(context, 'schedule'),
      ),
      PlannedReview(:final part) => ReviewChip(
        plan: plan,
        text: part == 0
            ? '$time Reviews · ${fmt(plan.reviewCount)}'
            : '$time Reviews, continued',
      ),
    };
  }
}

/// A block of the weekly schedule.
class WeeklyChip extends StatelessWidget {
  const WeeklyChip({
    super.key,
    required this.text,
    required this.color,
    this.onTap,
  });

  final String text;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: onTap,
      button: onTap != null,
      radius: tokens.r2,
      minSize: onTap == null ? 0 : 36,
      builder: (_, active) => Framed(
        color: color.withValues(alpha: active ? 0.34 : 0.2),
        borderColor: tokens.line,
        borderWidth: max(1, tokens.borderWidth),
        radius: tokens.r2,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: Text(text, style: body(context, size: 12.8)),
        ),
      ),
    );
  }
}

/// The reviews of a day, which open to their topics.
class ReviewChip extends ConsumerStatefulWidget {
  const ReviewChip({super.key, required this.plan, required this.text});

  /// For reviews that have no time on their day.
  ReviewChip.unplaced(this.plan, {super.key})
    : text = 'Reviews · ${fmt(plan.reviewCount)}';

  final DayPlan plan;
  final String text;

  @override
  ConsumerState<ReviewChip> createState() => _ReviewChipState();
}

class _ReviewChipState extends ConsumerState<ReviewChip> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final color = tokens.accent;
    final style = body(context, size: 12.8);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onTap: () => setState(() => _open = !_open),
          expanded: _open,
          radius: tokens.r2,
          builder: (_, active) => Framed(
            color: color.withValues(alpha: active ? 0.28 : 0.1),
            borderColor: edgeOf(context, color),
            borderWidth: max(1, tokens.borderWidth),
            dashed: true,
            radius: tokens.r2,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              spacing: 4,
              children: [
                Expanded(child: Text(widget.text, style: style)),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: tokens.ink,
                  applyTextScaling: true,
                ),
              ],
            ),
          ),
        ),
        if (_open) _ReviewDetails(widget.plan),
      ],
    );
  }
}

class _ReviewDetails extends ConsumerStatefulWidget {
  const _ReviewDetails(this.plan);

  final DayPlan plan;

  @override
  ConsumerState<_ReviewDetails> createState() => _ReviewDetailsState();
}

class _ReviewDetailsState extends ConsumerState<_ReviewDetails> {
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final plan = widget.plan;
    final today = ref.watch(todayProvider);
    final reviews = ref.watch(dayReviewsProvider(plan.day));
    final topics = reviews.topics;
    final shown = _all ? topics.length : min(_few, topics.length);
    final quiet = body(context, size: 12.8, color: tokens.mute);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          for (final (:topic, :count) in topics.take(shown))
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Expanded(
                  child: Text(
                    topic?.name ?? 'No topic',
                    style: body(context, size: 12.8),
                  ),
                ),
                Text(fmt(count), style: quiet),
              ],
            ),
          if (shown < topics.length)
            Btn(
              '+ ${full(topics.length - shown)} more topics',
              small: true,
              onPressed: () => setState(() => _all = true),
            ),
          if (plan.waitingReviews > 0)
            Text(
              waitingText(
                plan.reviewCount,
                plan.waitingReviews,
                limit: ref.watch(settingsProvider.select((s) => s.dailyCap)),
              ),
              style: quiet,
            ),
          if (plan.unplacedMinutes > 0)
            Text(
              '${full(plan.unplacedMinutes)} min do not fit in this day.',
              style: quiet,
            ),
          if (plan.day == today) ...[
            if (plan.reviewCount > 0)
              Btn(
                'Start',
                small: true,
                onPressed: () => goTo(context, 'review'),
              ),
          ] else if (reviews.recall case final recall?)
            Text(
              'Recall about ${(recall * 100).round()}% by then',
              style: quiet,
            ),
          DashedLine(color: edgeOf(context, tokens.accent)),
        ],
      ),
    );
  }
}

/// Everything the filters leave of a day, one below the other. Items at the
/// same time never cover each other.
class DayChips extends StatelessWidget {
  const DayChips({
    super.key,
    required this.plan,
    required this.off,
    required this.onEvent,
  });

  final DayPlan plan;
  final Set<String> off;
  final ValueChanged<CalEvent> onEvent;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      if (hasUnplacedOnly(plan))
        ReviewChip.unplaced(plan, key: const ValueKey('unplaced')),
      for (final item in shownItems(plan, off))
        PlanChip(key: itemKey(item), item: item, plan: plan, onEvent: onEvent),
      if (hidesAll(plan, off)) const Empty(nothingMatches),
    ],
  );
}

/// Whether there are reviews to show, but no time for any of them, or none that
/// the daily limit still allows.
bool hasUnplacedOnly(DayPlan plan) =>
    plan.reviewCount + plan.waitingReviews > 0 &&
    !plan.items.any((item) => item is PlannedReview);

/// Whether the filters leave nothing of a day that has something.
bool hidesAll(DayPlan plan, Set<String> off) =>
    plan.items.length + plan.reviewCount + plan.waitingReviews > 0 &&
    !showsAny(plan, off);

/// Whether the filters leave something of a day.
bool showsAny(DayPlan plan, Set<String> off) =>
    hasUnplacedOnly(plan) || shownItems(plan, off).isNotEmpty;

/// Keeps what is open while the plan changes around it.
Key itemKey(PlanItem item) => ValueKey(switch (item) {
  PlannedEvent(:final event) =>
    'event ${event.id}${event.repeat == null ? '' : ' ${event.start}'}',
  PlannedBlock(:final block, :final start) => 'block ${block.id} $start',
  PlannedReview(:final part) => 'review $part',
});
