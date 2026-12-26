import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'planner_data.dart';

/// A task to tick off. A tap on its text calls [onOpen].
class TaskRow extends ConsumerWidget {
  const TaskRow({
    super.key,
    required this.task,
    required this.onDone,
    required this.onOpen,
  });

  final Task task;
  final ValueChanged<bool> onDone;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(
      goalsProvider.select((goals) => goals.byId(task.goalId)),
    );
    final sub = [
      if (task.minutes > 0) minutesText(task.minutes),
      if (goal != null) goalName(goal),
    ].join(' · ');
    return CheckRow(
      value: task.doneAt != null,
      text: taskName(task),
      sub: sub.isEmpty ? null : sub,
      strike: true,
      trailing: task.due == null ? null : _Due(task: task),
      onChanged: onDone,
      onTap: onOpen,
    );
  }
}

class _Due extends ConsumerWidget {
  const _Due({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final text = dayText(task.due!, order, today);
    if (!isOverdue(task, today)) return Text(text);
    final tokens = BorrdTheme.of(context);
    // Marked with an icon, words and weight, not by colour alone.
    return Framed(
      color: tokens.accentSoft,
      borderColor: tokens.accent,
      radius: tokens.r1,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(
            Icons.error_outline,
            size: 15,
            color: tokens.ink,
            applyTextScaling: true,
          ),
          Flexible(
            child: Text(
              'Overdue · $text',
              style: body(context, size: 13.6, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ticks [task] off or opens it again. Throws if that cannot be saved.
void setDone(WidgetRef ref, Task task, bool done) {
  final repo = ref.read(taskRepoProvider);
  final newest = repo.get(task.id);
  if (newest == null) return;
  repo.save(
    newest.copyWith(doneAt: done ? ref.read(clockProvider).now() : null),
    base: newest,
    message: done
        ? 'Finished the task "${taskName(newest)}"'
        : 'Reopened the task "${taskName(newest)}"',
  );
}
