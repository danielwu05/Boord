import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import 'exercise_rows.dart';
import 'gym_data.dart';
import 'gym_state.dart';

const _types = [
  'Push',
  'Pull',
  'Legs',
  'Upper',
  'Lower',
  'Arms',
  'Full body',
  'Cardio',
];

/// Edits the workout of one weekday.
Future<void> showDayDialog(BuildContext context, int weekday) =>
    showBorrdDialog<void>(
      context,
      title: '${weekdayNames[weekday]} workout',
      builder: (context) => DayForm(weekday: weekday),
    );

class DayForm extends ConsumerStatefulWidget {
  const DayForm({super.key, required this.weekday});

  final int weekday;

  @override
  ConsumerState<DayForm> createState() => _DayFormState();
}

class _DayFormState extends ConsumerState<DayForm> {
  late final String _key = 'day:${widget.weekday}';
  late Draft _draft;
  late bool _restored;
  String? _error;

  /// Rebuilds the text boxes when their content is replaced.
  int _version = 0;

  @override
  void initState() {
    super.initState();
    final kept = ref.read(gymDraftsProvider)[_key];
    _restored = kept != null;
    _draft = kept ?? _fresh();
  }

  Draft _fresh() {
    final day = ref.read(gymProgramProvider)[widget.weekday];
    return Draft(
      name: day.name,
      rows: day.exercises.isEmpty
          ? [RowText()]
          : [for (final e in day.exercises) RowText.of(e)],
      base: day,
    );
  }

  void _changed() {
    ref.read(gymDraftsProvider.notifier).keep(_key, _draft);
    setState(() => _error = null);
  }

  void _discard() {
    ref.read(gymDraftsProvider.notifier).drop(_key);
    setState(() {
      _draft = _fresh();
      _restored = false;
      _error = null;
      _version++;
    });
  }

  void _save() {
    final (exercises, error) = readRows(_draft.rows);
    if (exercises == null) return setState(() => _error = error);
    if (exercises.isEmpty) {
      return setState(
        () => _error =
            'Add at least one exercise. For a day off, use Make rest day.',
      );
    }
    // After a rest day, an undo or a sync, the fields the user left alone are
    // no longer stored as shown, so everything is written.
    final base = _draft.base as GymDay?;
    final stored = ref.read(gymProgramProvider)[widget.weekday];
    final unchanged =
        base != null &&
        base.name == stored.name &&
        listEquals(base.exercises, stored.exercises);
    try {
      ref
          .read(gymDayRepoProvider)
          .save(
            GymDay(
              day: widget.weekday,
              name: workoutName(_draft.name.trim()),
              exercises: exercises,
            ),
            base: unchanged ? base : null,
            message: 'Changed the ${weekdayNames[widget.weekday]} workout',
          );
    } catch (error) {
      return setState(
        () => _error = '${saveProblem(error)}. Your changes are still here.',
      );
    }
    ref.read(gymDraftsProvider.notifier).drop(_key);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      if (_restored) RestoredNote(onDiscard: _discard),
      Field(
        key: ValueKey('name $_version'),
        label: 'Workout type',
        child: TextInput(
          initialValue: _draft.name,
          hint: 'Workout',
          onChanged: (text) {
            _draft.name = text;
            _changed();
          },
        ),
      ),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final type in _types)
            Btn(
              type,
              small: true,
              onPressed: () {
                _draft.name = type;
                _version++;
                _changed();
              },
            ),
        ],
      ),
      ExerciseRows(
        key: ValueKey('rows $_version'),
        rows: _draft.rows,
        onChanged: _changed,
      ),
      if (_error != null) FormError(_error!),
      Btn('Save day', primary: true, onPressed: _save),
    ],
  );
}
