import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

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
import 'streak.dart';

const _cell = 36.0;

/// The last days of every habit up to today: 30, 14 on tablets and 7 on phones.
class HabitGrid extends ConsumerWidget {
  const HabitGrid({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(habitsProvider);
    final today = ref.watch(todayProvider);
    final size = ScreenSize.of(context);
    final count = switch (size) {
      ScreenSize.phone => 7,
      ScreenSize.tablet => 14,
      _ => 30,
    };
    final days = [for (var i = count - 1; i >= 0; i--) today.addDays(-i)];
    return size == ScreenSize.phone
        ? _Stacked(habits, days)
        : _Table(habits, days);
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

/// Names and streaks stay in place while the days between them scroll, when
/// the window is too narrow for all of them.
class _Table extends StatefulWidget {
  const _Table(this.habits, this.days);

  final List<Habit> habits;
  final List<Day> days;

  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final tokens = BorrdTheme.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      final width = constraints.maxWidth;
      final headHeight = scaler.scale(22);
      final rowHeight = max(_cell + 4, scaler.scale(44));
      final streak = scaler.scale(52);
      final needed = _cell * widget.days.length;
      final name = max(
        min(scaler.scale(130), width * 0.28),
        min(260.0, width - streak - needed),
      );
      final shown = width - streak - name;
      final scrolls = needed > shown;
      final inner = max(needed, shown);

      Widget column(Widget? head, Widget Function(Habit) cell) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: headHeight, child: head),
          for (final habit in widget.habits)
            SizedBox(
              key: ValueKey(habit.id),
              height: rowHeight,
              child: cell(habit),
            ),
        ],
      );

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: name,
            child: column(null, (habit) => _Name(habit, fixed: true)),
          ),
          SizedBox(
            width: shown,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: PointerDeviceKind.values.toSet(),
              ),
              child: RawScrollbar(
                controller: _scroll,
                thumbVisibility: scrolls,
                thumbColor: tokens.mute,
                radius: Radius.circular(tokens.r1),
                thickness: 6,
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  // Starts at today.
                  reverse: true,
                  padding: EdgeInsets.only(bottom: scrolls ? 12 : 0),
                  child: SizedBox(
                    width: inner,
                    child: column(
                      Row(
                        children: [
                          for (final day in widget.days)
                            Expanded(child: _Date(day, widget.days)),
                        ],
                      ),
                      (habit) => _Ticks(habit, widget.days),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: streak,
            child: column(
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Streak',
                  style: body(context, size: 12, color: tokens.mute),
                ),
              ),
              (habit) => Align(
                alignment: Alignment.centerRight,
                child: _Streak(habit),
              ),
            ),
          ),
        ],
      );
    },
  );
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
          child: fixed ? OpensInFull(child: text) : text,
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
