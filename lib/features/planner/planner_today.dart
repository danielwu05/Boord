import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../shell/tick_guard.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'planner_data.dart';
import 'planner_edits.dart';
import 'task_row.dart';

/// The tasks for today, on the Today page.
class PlanBlock extends ConsumerStatefulWidget {
  const PlanBlock({super.key});

  @override
  ConsumerState<PlanBlock> createState() => _PlanBlockState();
}

class _PlanBlockState extends ConsumerState<PlanBlock> {
  static const _limit = 5;

  final _guard = TickGuard();
  bool _failed = false;

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  void _setDone(Task task, bool done) {
    if (!_guard.take()) return;
    var failed = false;
    try {
      setDone(context, task, done);
    } catch (_) {
      failed = true;
    }
    if (failed != _failed) setState(() => _failed = failed);
  }

  @override
  Widget build(BuildContext context) {
    final tasks = tasksForDay(
      ref.watch(tasksProvider),
      ref.watch(todayProvider),
    );
    final done = tasks.where((task) => task.doneAt != null).length;
    return Block(
      title: 'Plan',
      trailing: Text('${full(done)}/${full(tasks.length)} done'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProgressBar(done / max(1, tasks.length), label: 'Tasks done'),
          const SizedBox(height: 8),
          if (_failed)
            Semantics(
              liveRegion: true,
              child: Text(
                'This could not be saved. Please try again.',
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          if (tasks.isEmpty)
            const Empty('No tasks planned.')
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final task in tasks.take(_limit))
                  TaskRow(
                    key: ValueKey(task.id),
                    task: task,
                    onDone: (done) => _setDone(task, done),
                    onOpen: () => goTo(context, 'planner', args: task),
                  ),
              ],
            ),
          MoreLine(tasks.length - _limit),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              tasks.isEmpty ? 'Add a task' : 'Open planner',
              small: true,
              onPressed: () => goTo(
                context,
                'planner',
                args: tasks.isEmpty ? const Task(id: '', title: '') : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
