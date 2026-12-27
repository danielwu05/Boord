import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import 'edit_dialog.dart';
import 'planner_edits.dart';

/// Edits [goal], or a new one when its id is empty.
Future<void> editGoal(BuildContext context, Goal goal) {
  final edit = _GoalEdit(goal);
  return showEditDialog(
    context,
    title: goal.id.isEmpty ? 'New goal' : 'Edit goal',
    isChanged: () => edit.changed,
    builder: (_) => _GoalForm(edit),
  );
}

class _GoalEdit {
  _GoalEdit(this.base) : title = base.title, percent = '${base.percent}';

  /// The goal as it was when the editor opened.
  final Goal base;

  String title, percent;

  bool get changed =>
      title.trim() != base.title.trim() || percent.trim() != '${base.percent}';
}

class _GoalForm extends ConsumerStatefulWidget {
  const _GoalForm(this.edit);

  final _GoalEdit edit;

  @override
  ConsumerState<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends ConsumerState<_GoalForm> {
  static const _step = 5;

  _GoalEdit get _edit => widget.edit;

  late final _percent = TextEditingController(text: _edit.percent);
  String? _problem;
  bool _done = false;

  @override
  void dispose() {
    _percent.dispose();
    super.dispose();
  }

  /// Null when it is not a whole number from 0 to 100.
  int? get _value {
    final value = int.tryParse(_edit.percent.trim());
    return value == null || value < 0 || value > 100 ? null : value;
  }

  void _change(void Function() change) => setState(() {
    change();
    _problem = null;
  });

  void _stepBy(int by) {
    final value = ((_value ?? _edit.base.percent) + by).clamp(0, 100);
    _percent.text = '$value';
    _change(() => _edit.percent = '$value');
  }

  void _save() {
    if (_done) return;
    final base = _edit.base;
    final title = _edit.title.trim();
    final percent = _value;
    if (title.isEmpty) {
      return setState(() => _problem = 'Write what you want to reach.');
    }
    if (percent == null) {
      return setState(() => _problem = 'Write the progress, from 0 to 100.');
    }
    if (base.id.isNotEmpty && ref.read(goalRepoProvider).get(base.id) == null) {
      return setState(() => _problem = deletedMeanwhile('goal'));
    }
    try {
      ref
          .read(goalRepoProvider)
          .save(
            base.copyWith(title: title, percent: percent),
            base: base.id.isEmpty ? null : base,
            message: base.id.isEmpty
                ? 'Added the goal "$title"'
                : percent != base.percent
                ? 'Set the goal "$title" to $percent%'
                : 'Changed the goal "$title"',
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
      deleteGoal(context, _edit.base.id);
    } catch (_) {
      return setState(() => _problem = 'This could not be deleted.');
    }
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = _edit.base.id.isEmpty;
    final value = _value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Goal',
          child: TextInput(
            initialValue: _edit.title,
            hint: 'What do you want to reach?',
            autofocus: isNew,
            onChanged: (text) => _change(() => _edit.title = text),
            onSubmitted: (_) => _save(),
          ),
        ),
        Field(
          label: 'Progress in percent',
          child: Row(
            spacing: 8,
            children: [
              IconBtn(
                Icons.remove,
                label: 'Less progress',
                onPressed: value == 0 ? null : () => _stepBy(-_step),
              ),
              Expanded(
                child: TextInput(
                  controller: _percent,
                  keyboardType: TextInputType.number,
                  onChanged: (text) => _change(() => _edit.percent = text),
                  onSubmitted: (_) => _save(),
                ),
              ),
              IconBtn(
                Icons.add,
                label: 'More progress',
                onPressed: value == 100 ? null : () => _stepBy(_step),
              ),
            ],
          ),
        ),
        ExcludeSemantics(child: ProgressBar((value ?? 0) / 100)),
        const SizedBox(height: 14),
        FormEnd(
          problem: _problem,
          saveLabel: isNew ? 'Add goal' : 'Save',
          onSave: _save,
          onDelete: isNew ? null : _delete,
        ),
      ],
    );
  }
}
