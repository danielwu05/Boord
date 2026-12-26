import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/day.dart';
import '../data/providers.dart';
import '../data/settings.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'format.dart';

/// A form input for a day, which is picked from a month. Put it in a `Field`.
class DayInput extends ConsumerWidget {
  const DayInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint = 'No date',
    this.canClear = false,
  });

  final Day? value;
  final ValueChanged<Day?> onChanged;

  /// Shown while [value] is null.
  final String hint;

  /// Whether the user can go back to no day.
  final bool canClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return FieldCaption(
      builder: (context, caption) => _build(context, caption, order),
    );
  }

  Widget _build(BuildContext context, String? label, DateOrder order) {
    final tokens = BorrdTheme.of(context);
    final day = value;
    final text = day == null
        ? hint
        : '${formatShortDay(day, order)} ${day.year}';
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Pressable(
            onTap: () async {
              final picked = await pickDay(
                context,
                title: label ?? 'Choose a day',
                selected: day,
              );
              if (picked != null && context.mounted) onChanged(picked);
            },
            label: [?label, text].join(', '),
            minSize: 44,
            radius: tokens.r2,
            builder: (context, active) => Framed(
              color: active ? tokens.fill2 : tokens.fill,
              borderColor: tokens.line,
              borderWidth: max(1, tokens.borderWidth),
              radius: tokens.r2,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      text,
                      style: body(
                        context,
                        color: day == null ? tokens.mute : tokens.ink,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 18,
                    color: tokens.mute,
                    applyTextScaling: true,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (canClear && day != null)
          IconBtn(
            Icons.close,
            label: 'Remove the date',
            onPressed: () => onChanged(null),
          ),
      ],
    );
  }
}

/// Lets the user pick a day in a dialog. Null when they closed it.
Future<Day?> pickDay(
  BuildContext context, {
  required String title,
  Day? selected,
}) => showBorrdDialog<Day>(
  context,
  title: title,
  builder: (_) => _Month(selected: selected),
);

class _Month extends ConsumerStatefulWidget {
  const _Month({required this.selected});

  final Day? selected;

  @override
  ConsumerState<_Month> createState() => _MonthState();
}

class _MonthState extends ConsumerState<_Month> {
  late Day _shown = widget.selected ?? ref.read(todayProvider);

  void _go(int months) =>
      setState(() => _shown = Day(_shown.year, _shown.month + months, 1));

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final today = ref.watch(todayProvider);
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final first = Day(_shown.year, _shown.month, 1);
    final last = Day(_shown.year, _shown.month + 1, 0);
    final before = (first.weekday - weekStart.weekday + 7) % 7;
    final weeks = ((before + last.date) / 7).ceil();
    final start = first.addDays(-before);

    Widget cell(Day day) {
      if (day.month != _shown.month) return const SizedBox(height: 44);
      final on = day == widget.selected;
      return Pressable(
        onTap: () => Navigator.pop(context, day),
        label: '${formatLongDay(day, order)} ${day.year}',
        selected: on,
        minSize: 44,
        radius: tokens.r2,
        ringInside: true,
        builder: (context, active) => Framed(
          color: on ? tokens.accent : (active ? tokens.fill2 : null),
          borderColor: day == today ? tokens.accent : null,
          borderWidth: 1.5,
          radius: tokens.r2,
          child: Center(
            child: Text(
              '${day.date}',
              style: body(
                context,
                color: on ? tokens.onAccent : tokens.ink,
                weight: day == today ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      );
    }

    // Seven columns only have room for so much.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              IconBtn(
                Icons.chevron_left,
                label: 'Previous month',
                onPressed: () => _go(-1),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    DateFormat('MMMM y').format(first.at(12)),
                    textAlign: TextAlign.center,
                    style: display(context, weight: FontWeight.w700),
                  ),
                ),
              ),
              IconBtn(
                Icons.chevron_right,
                label: 'Next month',
                onPressed: () => _go(1),
              ),
            ],
          ),
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(
                      DateFormat('EE').format(start.addDays(i).at(12)),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      style: body(context, size: 12, color: tokens.mute),
                    ),
                  ),
              ],
            ),
          ),
          for (var week = 0; week < weeks; week++)
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(child: cell(start.addDays(week * 7 + i))),
              ],
            ),
        ],
      ),
    );
  }
}
