import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/tick_guard.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'goal_dialog.dart';
import 'planner_data.dart';
import 'planner_edits.dart';
import 'task_dialog.dart';
import 'task_row.dart';

/// Goals and tasks. Opened with a [Task] or [Goal] it shows that one, and with
/// one without an id it starts a new one.
class PlannerPage extends ConsumerStatefulWidget {
  const PlannerPage({super.key});

  @override
  ConsumerState<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends ConsumerState<PlannerPage> {
  /// What went wrong. What went well is in the Undo bar.
  String? _problem;
  bool _started = false, _isEditing = false;
  final _guard = TickGuard();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final task = argsOf<Task>(context), goal = argsOf<Goal>(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (task != null) _openTask(task);
      if (goal != null) _openGoal(goal);
    });
  }

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  void _say(String? problem) => setState(() => _problem = problem);

  Future<void> _openTask(Task task) async {
    final newest = task.id.isEmpty
        ? task
        : ref.read(taskRepoProvider).get(task.id);
    if (newest == null) return _say('That task was deleted.');
    await _openOnce(() => editTask(context, newest));
  }

  Future<void> _openGoal(Goal goal) async {
    final newest = goal.id.isEmpty
        ? goal
        : ref.read(goalRepoProvider).get(goal.id);
    if (newest == null) return _say('That goal was deleted.');
    await _openOnce(() => editGoal(context, newest));
  }

  /// Several key presses can come before the dialog is there.
  Future<void> _openOnce(Future<void> Function() open) async {
    if (_isEditing) return;
    _isEditing = true;
    try {
      await open();
    } finally {
      _isEditing = false;
    }
  }

  void _setDone(Task task, bool done) {
    if (!_guard.take()) return;
    String? problem;
    try {
      setDone(context, task, done);
    } catch (_) {
      problem = 'This could not be saved. Please try again.';
    }
    if (problem != _problem) _say(problem);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Planner',
          actions: [
            Btn(
              'Task',
              icon: Icons.add,
              primary: true,
              onPressed: () => _openTask(const Task(id: '', title: '')),
            ),
          ],
        ),
        if (problem != null) _Notice(text: problem, onClose: () => _say(null)),
        TwoCol(
          first: _Goals(onOpen: _openGoal),
          second: _Tasks(onOpen: _openTask, onDone: _setDone),
        ),
      ],
    );
  }
}

class _Goals extends ConsumerWidget {
  const _Goals({required this.onOpen});

  final ValueChanged<Goal> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider);
    final tasks = ref.watch(goalTasksProvider);
    return Block(
      title: 'Goals',
      trailing: Btn(
        'Goal',
        icon: Icons.add,
        small: true,
        onPressed: () => onOpen(const Goal(id: '', title: '')),
      ),
      child: goals.isEmpty
          ? const Empty('No goals yet. Add one to follow your progress.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final goal in goals)
                  ListRow(
                    text: goalName(goal),
                    sub: switch (tasks[goal.id]) {
                      final count? =>
                        '${full(count.done)} of ${full(count.all)} '
                            '${count.all == 1 ? 'task' : 'tasks'} done',
                      null => null,
                    },
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        ExcludeSemantics(
                          child: ProgressBar(goal.percent / 100, width: 90),
                        ),
                        ColumnText(
                          '${goal.percent}%',
                          among: const ['100%'],
                          atEnd: true,
                        ),
                      ],
                    ),
                    onTap: () => onOpen(goal),
                  ),
              ],
            ),
    );
  }
}

class _Tasks extends ConsumerStatefulWidget {
  const _Tasks({required this.onOpen, required this.onDone});

  final ValueChanged<Task> onOpen;
  final void Function(Task task, bool done) onDone;

  @override
  ConsumerState<_Tasks> createState() => _TasksState();
}

class _TasksState extends ConsumerState<_Tasks> {
  int _limit = 25;

  @override
  Widget build(BuildContext context) {
    final tasks = inPlannerOrder(ref.watch(tasksProvider));
    final today = ref.watch(todayProvider);
    final done = tasks.where((task) => task.doneAt != null).length;
    final overdue = tasks.where((task) => isOverdue(task, today)).length;
    final hidden = tasks.length - _limit;
    return Block(
      title: 'Tasks',
      trailing: Text(
        [
          if (overdue > 0) '${full(overdue)} overdue',
          '${full(done)}/${full(tasks.length)} done',
        ].join(' · '),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProgressBar(done / max(1, tasks.length), label: 'Tasks done'),
          const SizedBox(height: 8),
          if (tasks.isEmpty)
            const Empty('Nothing planned. Add a task or a study goal.')
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final task in tasks.take(_limit))
                  TaskRow(
                    key: ValueKey(task.id),
                    task: task,
                    onDone: (done) => widget.onDone(task, done),
                    onOpen: () => widget.onOpen(task),
                  ),
              ],
            ),
          if (hidden > 0) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                hidden <= 100
                    ? 'Show all ${full(tasks.length)}'
                    : 'Show 100 more of ${full(tasks.length)}',
                small: true,
                onPressed: () => setState(() => _limit += 100),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Framed(
        color: tokens.card,
        borderColor: tokens.line,
        radius: tokens.r2,
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(text, style: body(context, size: 14.4)),
              ),
            ),
            IconBtn(
              Icons.close,
              label: 'Close the message',
              small: true,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
