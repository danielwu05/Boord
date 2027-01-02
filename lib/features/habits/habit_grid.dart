import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'habit_data.dart';
import 'habit_dialog.dart';
import '../../core/streak.dart';

const _cell = 36.0;

/// The last days of every habit up to today: 7 on phones, and elsewhere as many
/// as fit, up to 30.
class HabitGrid extends ConsumerWidget {
  const HabitGrid({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(habitsProvider);
    final today = ref.watch(todayProvider);
    List<Day> last(int count) => [
      for (var i = count - 1; i >= 0; i--) today.addDays(-i),
    ];
    if (ScreenSize.of(context) == ScreenSize.phone) {
      return _Stacked(habits, last(7));
    }
    final scaler = MediaQuery.textScalerOf(context);
    final streak = scaler.scale(52);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - streak;
        final least = min(scaler.scale(150), width * 0.3);
        final count = ((width - least) ~/ _cell).clamp(7, 30);
        return _Table(
          habits,
          last(count),
          name: max(least, min(260, width - _cell * count)),
          streak: streak,
        );
      },
    );
  }
}

/// Each habit above its days, since both do not fit side by side.
class _Stacked extends StatelessWidget {
  const _Stacked(this.habits, this.days);

  final List<Habit> habits;
  final List<Day> days;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [for (final day in days) Expanded(child: _Date(day, days))],
      ),
      for (final habit in habits)
        Padding(
          key: ValueKey(habit.id),
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(child: _Name(habit)),
                  _Streak(habit, unit: true),
                ],
              ),
              _Ticks(habit, days),
            ],
          ),
        ),
    ],
  );
}

/// Each habit in one row: its name, its days and its streak.
class _Table extends StatelessWidget {
  const _Table(
    this.habits,
    this.days, {
    required this.name,
    required this.streak,
  });

  final List<Habit> habits;
  final List<Day> days;

  /// The widths of the first and the last column.
  final double name, streak;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    Widget row(double height, Widget? first, Widget middle, Widget last) =>
        SizedBox(
          height: height,
          child: Row(
            children: [
              SizedBox(width: name, child: first),
              Expanded(child: middle),
              SizedBox(
                width: streak,
                child: Align(alignment: Alignment.centerRight, child: last),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          scaler.scale(22),
          null,
          Row(
            children: [
              for (final day in days) Expanded(child: _Date(day, days)),
            ],
          ),
          Text(
            'Streak',
            style: body(context, size: 12, color: BorrdTheme.of(context).mute),
          ),
        ),
        for (final habit in habits)
          KeyedSubtree(
            key: ValueKey(habit.id),
            child: row(
              max(_cell + 4, scaler.scale(44)),
              _Name(habit, fixed: true),
              _Ticks(habit, days),
              _Streak(habit),
            ),
          ),
      ],
    );
  }
}

/// The date above a column. The last one is today.
class _Date extends StatelessWidget {
  const _Date(this.day, this.days);

  final Day day;
  final List<Day> days;

  @override
  Widget build(BuildContext context) {
    final today = day == days.last;
    final tokens = BorrdTheme.of(context);
    // Every tick says its whole date.
    return ExcludeSemantics(
      child: Text(
        '${day.date}',
        textAlign: TextAlign.center,
        style: body(
          context,
          size: 12,
          weight: today ? FontWeight.w700 : FontWeight.w400,
          color: today ? tokens.ink : tokens.mute,
        ),
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name(this.habit, {this.fixed = false});

  final Habit habit;

  /// Whether the height is given. A longer name is cut then, and the dialog
  /// that a tap opens has it in full.
  final bool fixed;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      habit.name,
      maxLines: fixed ? 2 : null,
      overflow: fixed ? TextOverflow.ellipsis : null,
      style: body(context, size: fixed ? 14.4 : 16).copyWith(height: 1.25),
    );
    return Pressable(
      onTap: () => openHabitDialog(context, habit),
      radius: BorrdTheme.of(context).r1,
      builder: (_, _) => Align(
        alignment: Alignment.centerLeft,
        heightFactor: fixed ? null : 1,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              // In the table the pencils are below each other.
              if (fixed)
                Expanded(child: OpensInFull(child: text))
              else
                Flexible(child: text),
              Icon(
                Icons.edit_outlined,
                size: 16,
                color: BorrdTheme.of(context).mute,
                semanticLabel: 'Edit or delete',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Streak extends ConsumerWidget {
  const _Streak(this.habit, {this.unit = false});

  final Habit habit;
  final bool unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streak = currentStreak(
      ref.watch(doneDaysProvider(habit.id)),
      ref.watch(todayProvider),
    );
    return Text(
      unit ? '${fmt(streak)} d' : fmt(streak),
      semanticsLabel: '${days(streak)} streak',
      style: body(context, size: 14.4, weight: FontWeight.w700),
    );
  }
}

class _Ticks extends ConsumerWidget {
  const _Ticks(this.habit, this.days);

  final Habit habit;
  final List<Day> days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final done = ref.watch(doneDaysProvider(habit.id));
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return Row(
      children: [
        for (final day in days)
          Expanded(
            child: Pressable(
              label: '${habit.name}, ${formatShortDay(day, order)}',
              checked: done.contains(day),
              radius: tokens.r2,
              ringInside: true,
              onTap: () => tryWrite(
                context,
                () => tickHabit(
                  ref.read(reposProvider),
                  habit,
                  day,
                  done: !done.contains(day),
                  today: ref.read(todayProvider),
                  dayText: formatShortDay(day, order),
                ),
              ),
              builder: (_, active) => Center(
                heightFactor: 1,
                child: Framed(
                  color: done.contains(day)
                      ? tokens.ink
                      : (active ? tokens.fill2 : null),
                  borderColor: done.contains(day) ? tokens.ink : tokens.line,
                  borderWidth: 1.5,
                  radius: tokens.r1,
                  child: const SizedBox.square(dimension: 19),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
