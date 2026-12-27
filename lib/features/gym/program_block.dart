import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'day_dialog.dart';
import 'draft_notice.dart';
import 'gym_data.dart';
import 'gym_state.dart';

/// The week, one card a day.
class ProgramBlock extends ConsumerWidget {
  const ProgramBlock({super.key, required this.editing});

  final bool editing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final program = ref.watch(gymProgramProvider);
    final today = ref.watch(todayProvider).weekday;
    final first = ref.watch(
      settingsProvider.select((s) => s.weekStart.weekday),
    );
    final week = [for (var i = 0; i < 7; i++) program[(first + i) % 7]];
    final count = program.where(isTraining).length;
    return Block(
      title: 'Training program',
      trailing: Text('$count training ${count == 1 ? 'day' : 'days'} a week'),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 8.0;
          final scaler = MediaQuery.textScalerOf(context);
          // On desktop the week is one row, as long as the cards stay usable.
          final oneRow =
              !ScreenSize.of(context).isNarrow &&
              box.maxWidth >= 7 * scaler.scale(92) + 6 * gap;
          final columns = oneRow
              ? 7
              : max(1, (box.maxWidth + gap) ~/ (scaler.scale(180) + gap));
          final width = (box.maxWidth - gap * (columns - 1)) / columns;
          final cards = Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final day in week)
                SizedBox(
                  width: width,
                  child: _DayCard(
                    day: day,
                    program: program,
                    today: day.day == today,
                    editing: editing,
                  ),
                ),
            ],
          );
          if (!editing) return cards;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _Types(week: week),
              cards,
            ],
          );
        },
      ),
    );
  }
}

/// Adds a ready-made workout to the first day off of [week].
class _Types extends ConsumerWidget {
  const _Types({required this.week});

  final List<GymDay> week;

  void _add(BuildContext context, WidgetRef ref, GymDay rest, String type) {
    final (name, exercises) = workoutTypes[type]!;
    final repo = ref.read(gymDayRepoProvider);
    final weekday = weekdayNames[rest.day];
    final added = GymDay(day: rest.day, name: name, exercises: exercises);
    repo.save(added, message: 'Added the workout $name on $weekday');
    showUndo(
      context,
      'Added $name on $weekday.',
      () => restoreDay(repo, added, rest, message: 'Removed the workout $name'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rest = week.where((d) => !isTraining(d)).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final type in workoutTypes.keys)
              Btn(
                type,
                icon: Icons.add,
                small: true,
                onPressed: rest == null
                    ? null
                    : () => _add(context, ref, rest, type),
              ),
          ],
        ),
        Text(
          rest == null
              ? 'Every day already has a workout. Remove one to add another.'
              : 'New types go on the first rest day '
                    '(${weekdayNames[rest.day]}). Move them in the training '
                    'program below.',
          style: body(context, color: BorrdTheme.of(context).mute),
        ),
      ],
    );
  }
}

class _DayCard extends ConsumerWidget {
  const _DayCard({
    required this.day,
    required this.program,
    required this.today,
    required this.editing,
  });

  final GymDay day;
  final List<GymDay> program;
  final bool today, editing;

  void _move(WidgetRef ref, int by) {
    final other = program[(day.day + by) % 7];
    swapDays(ref.read(reposProvider), day, other);
    ref.read(gymDraftsProvider.notifier).swapDays(day.day, other.day);
  }

  void _rest(BuildContext context, WidgetRef ref) {
    final repo = ref.read(gymDayRepoProvider);
    final old = day;
    final name = weekdayNames[old.day];
    final rest = GymDay(day: old.day);
    repo.save(rest, message: 'Made $name a rest day');
    showUndo(
      context,
      'Made $name a rest day.',
      () => restoreDay(repo, rest, old, message: 'Restored the $name workout'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final training = isTraining(day);
    final what = training ? workoutName(day.name) : 'rest day';
    final muted = body(context, size: 13.6, color: tokens.mute);
    final draftKey = 'day:${day.day}';
    final unsaved = ref.watch(
      gymDraftsProvider.select((d) => d.containsKey(draftKey)),
    );
    return Framed(
      borderColor: today ? tokens.ink : tokens.line,
      borderWidth: today ? 2.5 : 1.5,
      radius: tokens.r2,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          // Shrinks in a narrow card rather than break inside the word.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              weekdayNames[day.day],
              style: display(context, weight: FontWeight.w700),
            ),
          ),
          if (today) Text('Today', style: muted),
          if (training)
            ExpandableText(workoutName(day.name), style: muted)
          else
            Text('Rest day', style: muted),
          for (final e in day.exercises)
            ExpandableText(
              '${e.name} · ${e.sets}×${e.reps}'
              '${e.kg > 0 ? ' · ${kgText(e.kg)} kg' : ''}',
              style: body(context, size: 13.6),
            ),
          if (unsaved)
            DraftNotice(
              draftKey: draftKey,
              onContinue: () => showDayDialog(context, day.day),
            ),
          if (editing) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                IconBtn(
                  Icons.arrow_back,
                  small: true,
                  label: 'Move $what to ${weekdayNames[(day.day + 6) % 7]}',
                  onPressed: () => _move(ref, -1),
                ),
                IconBtn(
                  Icons.arrow_forward,
                  small: true,
                  label: 'Move $what to ${weekdayNames[(day.day + 1) % 7]}',
                  onPressed: () => _move(ref, 1),
                ),
              ],
            ),
            if (training) ...[
              Btn(
                'Edit',
                small: true,
                onPressed: () => showDayDialog(context, day.day),
              ),
              Btn(
                'Make rest day',
                small: true,
                onPressed: () => _rest(context, ref),
              ),
            ] else
              Btn(
                'Make training day',
                small: true,
                onPressed: () => showDayDialog(context, day.day),
              ),
          ],
        ],
      ),
    );
  }
}
