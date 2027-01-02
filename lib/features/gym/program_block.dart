import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'day_dialog.dart';
import 'draft_notice.dart';
import 'exercise_rows.dart';
import 'gym_data.dart';
import 'gym_state.dart';

/// The week, one card a day.
class ProgramBlock extends ConsumerStatefulWidget {
  const ProgramBlock({super.key, required this.editing});

  final bool editing;

  @override
  ConsumerState<ProgramBlock> createState() => _ProgramBlockState();
}

class _ProgramBlockState extends ConsumerState<ProgramBlock> {
  /// Why a rest or a move of a weekday failed, until that day changes or edit
  /// mode is left.
  final _problems = <int, String>{};

  @override
  void didUpdateWidget(ProgramBlock old) {
    super.didUpdateWidget(old);
    if (!widget.editing) _problems.clear();
  }

  /// Runs [write], and keeps why it could not be saved.
  bool _try(int weekday, VoidCallback write) {
    try {
      write();
    } catch (error) {
      setState(() => _problems[weekday] = saveProblem(error));
      return false;
    }
    setState(() => _problems.remove(weekday));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    ref.listen(gymProgramProvider, (before, now) {
      for (var d = 0; d < 7; d++) {
        final old = before![d], day = now[d];
        if (old.name != day.name || !listEquals(old.exercises, day.exercises)) {
          _problems.remove(d);
        }
      }
    });
    final program = ref.watch(gymProgramProvider);
    final today = ref.watch(todayProvider).weekday;
    final first = ref.watch(
      settingsProvider.select((s) => s.weekStart.weekday),
    );
    final week = [for (var i = 0; i < 7; i++) program[(first + i) % 7]];
    final count = program.where(isTraining).length;
    final unsaved = ref
        .watch(gymDraftsProvider.select((d) => d.keys.join(' ')))
        .split(' ')
        .toSet();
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
          // In a narrower card the words of a draft notice would break.
          final inside = width >= scaler.scale(130);
          final cards = Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final day in week)
                SizedBox(
                  width: width,
                  child: _DayCard(
                    key: ValueKey(day.day),
                    day: day,
                    program: program,
                    today: day.day == today,
                    editing: editing,
                    noticeInside: inside,
                    problem: inside ? _problems[day.day] : null,
                    onTry: (write) => _try(day.day, write),
                  ),
                ),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (editing) _Types(week: week),
              cards,
              if (!inside)
                for (final day in week)
                  if (_problems[day.day] case final problem?)
                    FormError('${weekdayNames[day.day]}: $problem'),
              if (!inside)
                for (final day in week)
                  if (unsaved.contains('day:${day.day}'))
                    DraftNotice(
                      key: ValueKey('draft ${day.day}'),
                      draftKey: 'day:${day.day}',
                      what: weekdayNames[day.day],
                      onContinue: () => showDayDialog(context, day.day),
                    ),
            ],
          );
        },
      ),
    );
  }
}

/// Adds a ready-made workout to the first day off of [week].
class _Types extends ConsumerStatefulWidget {
  const _Types({required this.week});

  final List<GymDay> week;

  @override
  ConsumerState<_Types> createState() => _TypesState();
}

class _TypesState extends ConsumerState<_Types> {
  String? _problem;

  void _add(GymDay rest, String type) {
    final (name, exercises) = workoutTypes[type]!;
    final repo = ref.read(gymDayRepoProvider);
    final weekday = weekdayNames[rest.day];
    final added = GymDay(day: rest.day, name: name, exercises: exercises);
    try {
      repo.save(added, message: 'Added the workout $name on $weekday');
    } catch (error) {
      return setState(() => _problem = saveProblem(error));
    }
    setState(() => _problem = null);
    showUndo(
      context,
      'Added $name on $weekday.',
      () => restoreDay(repo, added, rest, message: 'Removed the workout $name'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rest = widget.week.where((d) => !isTraining(d)).firstOrNull;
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
                onPressed: rest == null ? null : () => _add(rest, type),
              ),
          ],
        ),
        if (_problem != null) FormError(_problem!),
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
    super.key,
    required this.day,
    required this.program,
    required this.today,
    required this.editing,
    required this.noticeInside,
    required this.problem,
    required this.onTry,
  });

  final GymDay day;
  final List<GymDay> program;
  final bool today, editing;

  /// Whether the card is wide enough to hold a notice.
  final bool noticeInside;

  /// What failed here, when the card holds it.
  final String? problem;

  /// Runs a write and says whether it was saved.
  final bool Function(VoidCallback write) onTry;

  void _move(WidgetRef ref, int by) {
    final other = program[(day.day + by) % 7];
    if (!onTry(() => swapDays(ref.read(reposProvider), day, other))) return;
    ref.read(gymDraftsProvider.notifier).swapDays(day.day, other.day);
  }

  void _rest(BuildContext context, WidgetRef ref) {
    final repo = ref.read(gymDayRepoProvider);
    final old = day;
    final name = weekdayNames[old.day];
    final rest = GymDay(day: old.day);
    if (!onTry(() => repo.save(rest, message: 'Made $name a rest day'))) return;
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
      // A thicker border must not move the text.
      padding: EdgeInsets.all(today ? 7 : 8),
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
            Text(
              '${e.name} · ${e.sets}×${e.reps}'
              '${e.kg > 0 ? ' · ${kgText(e.kg)} kg' : ''}',
              style: body(context, size: 13.6),
            ),
          if (unsaved && noticeInside)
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
            if (problem != null) FormError(problem!),
          ],
        ],
      ),
    );
  }
}
