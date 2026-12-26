import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'edit_dialog.dart';
import 'goal_dialog.dart';
import 'planner_data.dart';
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
  /// What just happened, with a way back.
  ({String text, VoidCallback? undo})? _notice;
  bool _started = false;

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

  void _say(String text, [VoidCallback? undo]) =>
      setState(() => _notice = (text: text, undo: undo));

  /// Runs [write] and says so if it could not be saved.
  bool _try(VoidCallback write) {
    try {
      write();
      return true;
    } catch (_) {
      _say('This could not be saved. Please try again.');
      return false;
    }
  }

  Future<void> _openTask(Task task) async {
    final repo = ref.read(taskRepoProvider);
    final newest = task.id.isEmpty ? task : repo.get(task.id);
    if (newest == null) return _say('That task was deleted.');
    final end = await editTask(context, newest);
    if (!mounted || end != EditEnd.deleted) return;
    final last = repo.get(newest.id) ?? newest;
    final name = taskName(last);
    if (_try(() => repo.delete(last.id, message: 'Deleted the task "$name"'))) {
      _say(
        'Deleted "$name".',
        () => repo.save(last, message: 'Restored the task "$name"'),
      );
    }
  }

  Future<void> _openGoal(Goal goal) async {
    final repo = ref.read(goalRepoProvider);
    final newest = goal.id.isEmpty ? goal : repo.get(goal.id);
    if (newest == null) return _say('That goal was deleted.');
    final end = await editGoal(context, newest);
    if (!mounted || end != EditEnd.deleted) return;
    final last = repo.get(newest.id) ?? newest;
    final name = goalName(last);
    // The tasks keep the goal's id, so undoing brings the links back.
    if (_try(() => repo.delete(last.id, message: 'Deleted the goal "$name"'))) {
      _say(
        'Deleted "$name". Its tasks are still here.',
        () => repo.save(last, message: 'Restored the goal "$name"'),
      );
    }
  }

  void _setDone(Task task, bool done) {
    if (!_try(() => setDone(ref, task, done))) return;
    if (done) {
      _say('Finished "${taskName(task)}".', () => setDone(ref, task, false));
    } else {
      setState(() => _notice = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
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
        if (notice != null)
          _Notice(
            text: notice.text,
            onUndo: switch (notice.undo) {
              final undo? => () {
                if (_try(undo)) setState(() => _notice = null);
              },
              null => null,
            },
            onClose: () => setState(() => _notice = null),
          ),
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
                        Text('${goal.percent}%'),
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
  const _Notice({required this.text, this.onUndo, required this.onClose});

  final String text;
  final VoidCallback? onUndo;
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
            if (onUndo != null) Btn('Undo', small: true, onPressed: onUndo),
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
