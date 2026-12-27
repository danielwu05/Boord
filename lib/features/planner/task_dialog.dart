import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/day_input.dart';
import '../../ui/ui.dart';
import 'edit_dialog.dart';
import 'planner_edits.dart';
import 'planner_data.dart';

/// Edits [task], or a new one when its id is empty.
Future<void> editTask(BuildContext context, Task task) {
  final edit = _TaskEdit(task);
  return showEditDialog(
    context,
    title: task.id.isEmpty ? 'New task' : 'Edit task',
    isChanged: () => edit.changed,
    builder: (_) => _TaskForm(edit),
  );
}

class _TaskEdit {
  _TaskEdit(this.base)
    : title = base.title,
      due = base.due,
      goalId = base.goalId,
      minutes = '${base.minutes}';

  /// The task as it was when the editor opened.
  final Task base;

  String title, minutes;
  Day? due;
  String? goalId;

  bool get changed =>
      title.trim() != base.title.trim() ||
      minutes.trim() != '${base.minutes}' ||
      due != base.due ||
      goalId != base.goalId;
}

class _TaskForm extends ConsumerStatefulWidget {
  const _TaskForm(this.edit);

  final _TaskEdit edit;

  @override
  ConsumerState<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends ConsumerState<_TaskForm> {
  _TaskEdit get _edit => widget.edit;

  String? _problem;
  bool _done = false;

  void _change(void Function() change) => setState(() {
    change();
    _problem = null;
  });

  void _save() {
    if (_done) return;
    final base = _edit.base;
    final title = _edit.title.trim();
    final minutes = int.tryParse(_edit.minutes.trim());
    if (title.isEmpty) {
      return setState(() => _problem = 'Write what there is to do.');
    }
    // Minutes from elsewhere may be out of range, and can stay as they are.
    if (minutes == null ||
        (minutes < 1 || minutes > 24 * 60) && minutes != base.minutes) {
      return setState(() => _problem = 'Write the minutes, from 1 to 1440.');
    }
    if (base.id.isNotEmpty && ref.read(taskRepoProvider).get(base.id) == null) {
      return setState(() => _problem = deletedMeanwhile('task'));
    }
    try {
      ref
          .read(taskRepoProvider)
          .save(
            base.copyWith(
              title: title,
              due: _edit.due,
              goalId: _edit.goalId,
              minutes: minutes,
            ),
            base: base.id.isEmpty ? null : base,
            message: base.id.isEmpty
                ? 'Added the task "$title"'
                : 'Changed the task "$title"',
          );
    } catch (_) {
      return setState(() => _problem = notSaved);
    }
    _finish();
  }

  void _finish() {
    _done = true;
    Navigator.pop(context, true);
  }

  void _delete() {
    if (_done) return;
    try {
      deleteTask(context, _edit.base.id);
    } catch (_) {
      return setState(() => _problem = 'This could not be deleted.');
    }
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final goals = ref.watch(goalsProvider);
    final isNew = _edit.base.id.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Task',
          child: TextInput(
            initialValue: _edit.title,
            hint: 'What do you want to do?',
            autofocus: isNew,
            onChanged: (text) => _change(() => _edit.title = text),
            onSubmitted: (_) => _save(),
          ),
        ),
        Field(
          label: 'Due',
          child: DayInput(
            value: _edit.due,
            canClear: true,
            onChanged: (day) => _change(() => _edit.due = day),
          ),
        ),
        Field(
          label: 'Minutes',
          child: TextInput(
            initialValue: _edit.minutes,
            keyboardType: TextInputType.number,
            onChanged: (text) => _change(() => _edit.minutes = text),
            onSubmitted: (_) => _save(),
          ),
        ),
        if (goals.isNotEmpty)
          Field(
            label: 'Goal',
            child: SelectInput<String?>(
              options: [
                (null, 'No goal'),
                for (final goal in goals) (goal.id, goalName(goal)),
              ],
              // The goal may have been deleted.
              value: goals.byId(_edit.goalId)?.id,
              onChanged: (id) => _change(() => _edit.goalId = id),
            ),
          ),
        FormEnd(
          problem: _problem,
          saveLabel: isNew ? 'Add task' : 'Save',
          onSave: _save,
          onDelete: isNew ? null : _delete,
        ),
      ],
    );
  }
}
