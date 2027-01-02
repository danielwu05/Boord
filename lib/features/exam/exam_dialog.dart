import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/day_input.dart';
import '../../shell/undo.dart';
import '../../shell/topic_ticks.dart';
import '../../ui/ui.dart';
import '../planner/edit_dialog.dart';
import 'exam_data.dart';

/// Edits [exam], or a new one when its id is empty. Gives the id of the exam
/// that was saved.
Future<String?> editExam(BuildContext context, Exam exam) async {
  final edit = _Edit(exam);
  await showEditDialog(
    context,
    title: exam.id.isEmpty ? 'New exam' : 'Edit exam',
    isChanged: () => edit.exam != exam,
    builder: (_) => _Form(edit),
  );
  return edit.savedId;
}

class _Edit {
  _Edit(this.base) : exam = base, hasDay = base.id.isNotEmpty;

  final Exam base;
  Exam exam;

  /// A new exam has no day until the user picks one.
  bool hasDay;
  String? savedId;
}

class _Form extends ConsumerStatefulWidget {
  const _Form(this.edit);

  final _Edit edit;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  String? _problem;
  bool _done = false;

  _Edit get _edit => widget.edit;
  bool get _isNew => _edit.base.id.isEmpty;

  void _change(Exam exam) => setState(() {
    _edit.exam = exam;
    _problem = null;
  });

  void _finish() {
    _done = true;
    Navigator.pop(context, true);
  }

  void _save() {
    if (_done) return;
    final name = _edit.exam.name.trim();
    if (name.isEmpty) {
      return setState(() => _problem = 'Write which exam it is.');
    }
    if (!_edit.hasDay) {
      return setState(() => _problem = 'Choose the day of the exam.');
    }
    final repo = ref.read(examRepoProvider);
    if (!_isNew && repo.get(_edit.base.id) == null) {
      return setState(() => _problem = deletedMeanwhile('exam'));
    }
    try {
      _edit.savedId = repo
          .save(
            _edit.exam.copyWith(name: name),
            base: _isNew ? null : _edit.base,
            message: _isNew
                ? 'Added the exam "$name"'
                : 'Changed the exam "$name"',
          )
          .id;
    } catch (_) {
      return setState(() => _problem = notSaved);
    }
    _finish();
  }

  void _delete() {
    if (_done) return;
    final repo = ref.read(examRepoProvider);
    final last = repo.get(_edit.base.id);
    if (last != null) {
      final name = examName(last);
      try {
        repo.delete(last.id, message: 'Deleted the exam "$name"');
      } catch (_) {
        return setState(() => _problem = 'This could not be deleted.');
      }
      showUndo(
        context,
        'Deleted "$name".',
        () => repo.save(last, message: 'Restored the exam "$name"'),
      );
    }
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final exam = _edit.exam;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Exam',
          child: TextInput(
            initialValue: exam.name,
            hint: 'Which exam is it?',
            autofocus: _isNew,
            onChanged: (text) => _change(_edit.exam.copyWith(name: text)),
          ),
        ),
        Field(
          label: 'Day of the exam',
          child: DayInput(
            value: _edit.hasDay ? exam.day : null,
            hint: 'Choose a day',
            onChanged: (day) {
              if (day == null) return;
              _edit.hasDay = true;
              _change(_edit.exam.copyWith(day: day));
            },
          ),
        ),
        TopicTicks(
          label: 'Topics it covers',
          values: {...exam.topics},
          onChanged: (ids) =>
              _change(_edit.exam.copyWith(topics: ids.toList()..sort())),
        ),
        const SizedBox(height: 14),
        FormEnd(
          problem: _problem,
          saveLabel: _isNew ? 'Add exam' : 'Save',
          onSave: _save,
          onDelete: _isNew ? null : _delete,
        ),
      ],
    );
  }
}
