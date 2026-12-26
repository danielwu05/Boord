import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'birth_form.dart';
import 'life_grid.dart';
import 'life_weeks.dart';

/// The grid for the saved birth date, or null without a usable one.
final lifeWeeksProvider = Provider<LifeWeeks?>((ref) {
  final (birth, years) = ref.watch(
    settingsProvider.select((s) => (s.birthDate, s.lifeYears)),
  );
  if (birth == null) return null;
  final life = LifeWeeks.compute(
    birth: birth,
    today: ref.watch(todayProvider),
    years: years,
  );
  return life.isEmpty ? null : life;
});

String _date(Day day, DateOrder order) =>
    '${formatShortDay(day, order)} ${day.year}';

/// Which week `age * 52 + index` is: its number, first day and age.
String describeWeek(LifeWeeks life, int at, DateOrder order) {
  final cell = life.rows[at ~/ 52][at % 52];
  final two = cell.last.diff(cell.first) > 6;
  final when = switch (cell) {
    _ when cell == life.current => 'this week',
    _ when cell.week < life.lived => 'lived',
    _ => 'still ahead',
  };
  return [
    two
        ? 'Weeks ${full(cell.week + 1)} and ${full(cell.week + 2)}'
        : 'Week ${full(cell.week + 1)}',
    _date(cell.first, order),
    'age ${cell.age}',
    if (two) 'the last two weeks of this year',
    when,
  ].join(' · ');
}

class LifePage extends ConsumerStatefulWidget {
  const LifePage({super.key});

  @override
  ConsumerState<LifePage> createState() => _LifePageState();
}

class _LifePageState extends ConsumerState<LifePage> {
  /// Null follows the current week.
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final life = ref.watch(lifeWeeksProvider);
    // Another birth date makes another grid.
    ref.listen(
      settingsProvider.select((s) => s.birthDate),
      (_, _) => _selected = null,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 0,
      children: [
        PageTop(
          title: 'Weeks of your life',
          actions: [if (life != null) Btn('Change', onPressed: _change)],
        ),
        if (life == null)
          _ask(context)
        else ...[
          _stats(context, life),
          const SizedBox(height: 16),
          _grid(context, life),
        ],
      ],
    );
  }

  void _change() => showBorrdDialog<void>(
    context,
    title: 'Birth date and years',
    builder: (context) =>
        BirthForm(withYears: true, onSaved: () => Navigator.pop(context)),
  );

  Widget _ask(BuildContext context) {
    final birth = ref.watch(settingsProvider.select((s) => s.birthDate));
    return Block(
      title: 'Life in weeks',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Empty(
            birth == null
                ? 'Set your birth date to see your weeks.'
                : 'The saved birth date is in the future. Enter it again.',
          ),
          const BirthForm(),
        ],
      ),
    );
  }

  Widget _stats(BuildContext context, LifeWeeks life) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final years = life.rows.length;
    final weekday = DateFormat('EEEE').format(life.birth.at(12));
    final next = life.nextWeek!;
    return Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            'Every week starts on a $weekday, the day you were born',
            style: display(context, size: 16.8, weight: FontWeight.w700),
          ),
          Wrap(
            spacing: 32,
            runSpacing: 10,
            children: [
              BigNumber(
                value: fmt(life.lived),
                exact: full(life.lived),
                label: 'weeks lived',
              ),
              BigNumber(
                value: fmt(life.left),
                exact: full(life.left),
                label: 'weeks left of $years ${years == 1 ? 'year' : 'years'}',
                accent: true,
              ),
              BigNumber(value: '${life.percent}%', label: 'lived'),
            ],
          ),
          Text(
            life.current == null
                ? 'You are past the $years years shown.'
                : 'Your next week starts ${formatLongDay(next, order)}.',
            style: body(context, color: BorrdTheme.of(context).mute),
          ),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context, LifeWeeks life) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final last = life.rows.length * 52 - 1;
    final now = life.current;
    // The years shown can shrink below what was selected.
    final at = min(
      _selected ?? (now == null ? last : now.age * 52 + now.index),
      last,
    );
    void select(int cell) => setState(() => _selected = cell);
    Widget step(IconData icon, String label, int by) => IconBtn(
      icon,
      label: label,
      onPressed: at + by < 0 || at + by > last ? null : () => select(at + by),
    );
    return Block(
      title: 'Life in weeks',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          // Not the block's title, which would be cut on phones.
          Text(
            describeWeek(life, at, order),
            style: body(context, weight: FontWeight.w700),
          ),
          // For exact steps, since the squares are small.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              step(Icons.keyboard_double_arrow_left, 'Previous year', -52),
              step(Icons.chevron_left, 'Previous week', -1),
              step(Icons.chevron_right, 'Next week', 1),
              step(Icons.keyboard_double_arrow_right, 'Next year', 52),
            ],
          ),
          LifeGrid(
            life: life,
            selected: at,
            onSelected: select,
            describe: (cell) => describeWeek(life, cell, order),
          ),
          Text(
            'One row per year of age (two rows of 26 weeks on phones), one '
            'square per week. Filled squares are lived, the accent one is this '
            'week. Tap a square, or use the arrow keys, to see its date.',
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
