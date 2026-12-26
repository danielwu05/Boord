import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'gym_data.dart';
import 'gym_state.dart';

/// The exercises of a dialog, each with its name, sets, reps and weight.
class ExerciseRows extends StatelessWidget {
  const ExerciseRows({
    super.key,
    required this.rows,
    required this.onChanged,
  });

  final List<RowText> rows;

  /// Called after [rows] was changed in place.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    const numbers = TextInputType.numberWithOptions(decimal: true);
    Widget box(
      String label,
      String value,
      ValueChanged<String> set, [
      TextInputType? keyboard = numbers,
    ]) => Field(
      label: label,
      child: TextInput(
        initialValue: value,
        keyboardType: keyboard,
        onChanged: (text) {
          set(text);
          onChanged();
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final row in rows)
          Column(
            key: ValueKey(row.key),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              box('Exercise', row.name, (t) => row.name = t, null),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 6,
                children: [
                  Expanded(
                    child: box('Sets', row.sets, (t) => row.sets = t),
                  ),
                  Expanded(
                    child: box('Reps', row.reps, (t) => row.reps = t),
                  ),
                  Expanded(child: box('kg', row.kg, (t) => row.kg = t)),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IconBtn(
                      Icons.close,
                      label: row.name.trim().isEmpty
                          ? 'Remove exercise'
                          : 'Remove ${row.name}',
                      onPressed: () {
                        rows.remove(row);
                        onChanged();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Add exercise',
            icon: Icons.add,
            small: true,
            onPressed: () {
              rows.add(RowText());
              onChanged();
            },
          ),
        ),
      ],
    );
  }
}

/// The typed rows as exercises, or why they cannot be saved. Blank rows are
/// left out.
(List<Exercise>?, String?) readRows(List<RowText> rows) {
  final result = <Exercise>[];
  for (final row in rows) {
    if (row.isBlank) continue;
    final name = row.name.trim();
    if (name.isEmpty) return (null, 'Give every exercise a name.');
    int? count(String text) {
      final n = int.tryParse(text.trim());
      return n != null && n >= 1 && n <= 9999 ? n : null;
    }

    final sets = count(row.sets), reps = count(row.reps);
    if (sets == null || reps == null) {
      return (null, 'Sets and reps of $name must be whole numbers from 1.');
    }
    final kg = parseKg(row.kg);
    if (kg == null) {
      return (null, 'Weight must be a number of kilograms, such as 62.5.');
    }
    result.add(Exercise(name: name, sets: sets, reps: reps, kg: kg));
  }
  return (result, null);
}

/// Why a dialog could not be saved.
class FormError extends StatelessWidget {
  const FormError(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: body(context, weight: FontWeight.w700),
    ),
  );
}

/// Says that a dialog shows what was typed before, and offers to drop it.
class RestoredNote extends StatelessWidget {
  const RestoredNote({super.key, required this.onDiscard});

  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        'These changes are not saved yet.',
        style: body(context, color: BorrdTheme.of(context).mute),
      ),
      Btn('Discard changes', small: true, onPressed: onDiscard),
    ],
  );
}
