import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'gym_data.dart';

/// The latest session of a workout beside an earlier one.
class CompareBlock extends ConsumerStatefulWidget {
  const CompareBlock({super.key});

  @override
  ConsumerState<CompareBlock> createState() => _CompareBlockState();
}

class _CompareBlockState extends ConsumerState<CompareBlock> {
  String? _workout;
  bool _month = false;

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(gymSessionsProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    if (sessions.isEmpty) {
      return const Block(
        title: 'Compare sessions',
        child: Empty('No sessions logged yet. Log one to start comparing.'),
      );
    }
    final names = <String>[];
    for (final s in sessions) {
      if (!names.any((n) => sameWorkout(n, s.name))) names.add(s.name);
    }
    final selected = names.firstWhere(
      (n) => _workout != null && sameWorkout(n, _workout!),
      orElse: () => names.first,
    );
    final latest = sessions.firstWhere((s) => sameWorkout(s.name, selected));
    final earlier = _month
        ? fourWeeksBefore(sessions, latest)
        : previousOf(sessions, latest);
    return Block(
      title: 'Compare sessions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (names.length > 1)
            Semantics(
              label: 'Workout',
              explicitChildNodes: true,
              child: Seg<String>(
                options: [for (final n in names) (n, workoutName(n))],
                value: selected,
                onChanged: (name) => setState(() => _workout = name),
              ),
            ),
          Semantics(
            label: 'Compare with',
            explicitChildNodes: true,
            child: Seg<bool>(
              options: const [
                (false, 'Previous session'),
                (true, '4 weeks ago'),
              ],
              value: _month,
              onChanged: (month) => setState(() => _month = month),
            ),
          ),
          if (earlier == null)
            Empty(
              'There is no earlier ${workoutName(selected)} session to '
              'compare with yet.',
            )
          else
            ..._comparison(context, latest, earlier, order),
        ],
      ),
    );
  }

  List<Widget> _comparison(
    BuildContext context,
    GymSession latest,
    GymSession earlier,
    DateOrder order,
  ) => [
    Text(
      '${dateText(sessionDay(latest), order)} compared with '
      '${dateText(sessionDay(earlier), order)}',
      style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
    ),
    ComparisonRows(latest: latest, earlier: earlier),
  ];
}

/// One line for each exercise of [latest]: then, now and the difference.
class ComparisonRows extends StatelessWidget {
  const ComparisonRows({
    super.key,
    required this.latest,
    required this.earlier,
    this.limit,
  });

  final GymSession latest, earlier;
  final int? limit;

  @override
  Widget build(BuildContext context) {
    final pairs = pairUp(latest.exercises, earlier.exercises);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (now, before) in pairs.take(limit ?? pairs.length))
          _Line(now: now, before: before),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.now, required this.before});

  final Exercise now;
  final Exercise? before;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final old = before;
    final weighted = now.kg > 0 || (old?.kg ?? 0) > 0;
    // Without weight, sets and reps are what there is to compare.
    String load(Exercise e) => weighted ? kgText(e.kg) : '${e.sets}×${e.reps}';
    var change = 'new';
    var more = false;
    if (old != null) {
      final kg = now.kg - old.kg;
      final reps = now.sets * now.reps - old.sets * old.reps;
      String sign(num n) => n > 0 ? '+' : '−';
      change = kg != 0
          ? '${sign(kg)}${kgText(kg.abs())} kg'
          : reps != 0
          ? '${sign(reps)}${reps.abs()} reps in total'
          : 'same';
      more = kg > 0 || (kg == 0 && reps > 0);
    }
    final sets = '${now.sets}×${now.reps}';
    final was = old == null ? sets : '${old.sets}×${old.reps}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [
          ExpandableText(now.name, style: body(context)),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MergeSemantics(
                child: Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (old != null) ...[
                      Text(load(old), style: body(context)),
                      Icon(
                        Icons.arrow_forward,
                        size: 16,
                        color: tokens.mute,
                        semanticLabel: 'to',
                        applyTextScaling: true,
                      ),
                    ],
                    Text(
                      weighted ? '${load(now)} kg' : load(now),
                      style: body(context),
                    ),
                  ],
                ),
              ),
              ChipLabel(change, accent: more),
              if (weighted)
                Text(
                  was == sets ? sets : 'was $was, now $sets',
                  style: body(context, size: 13.6, color: tokens.mute),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
