import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// What was typed into the form and is not saved yet, so that closing the
/// dialog never loses it.
final birthDraftProvider = Provider<Map<String, String>>((ref) {
  final typed = <String, String>{};
  ref.onDispose(ref.read(unsavedProvider).watch(() => typed.isNotEmpty));
  return typed;
});

/// Asks for the birth date, and with [withYears] also how many years to show.
class BirthForm extends ConsumerStatefulWidget {
  const BirthForm({super.key, this.withYears = false, this.onSaved});

  final bool withYears;
  final VoidCallback? onSaved;

  @override
  ConsumerState<BirthForm> createState() => _BirthFormState();
}

class _BirthFormState extends ConsumerState<BirthForm> {
  late final Map<String, String> _typed = ref.read(birthDraftProvider);
  String? _error;

  String _value(String key) {
    final settings = ref.read(settingsProvider);
    final birth = settings.birthDate;
    return _typed[key] ??
        switch (key) {
          'Day' => birth?.date.toString(),
          'Month' => birth?.month.toString(),
          'Year' => birth?.year.toString(),
          _ => '${settings.lifeYears}',
        } ??
        '';
  }

  /// The birth date, or why what was typed is not one.
  (Day?, String?) _read() {
    int? number(String key) => int.tryParse(_value(key).trim());
    final d = number('Day'), m = number('Month'), y = number('Year');
    if (d == null || m == null || y == null) {
      return (null, 'Enter the day, month and year as numbers.');
    }
    if (y < 1900) return (null, 'The year must be 1900 or later.');
    final day = Day(y, m, d);
    if (day.year != y || day.month != m || day.date != d) {
      return (null, 'There is no such date.');
    }
    if (day.compareTo(ref.read(todayProvider)) > 0) {
      return (null, 'Your birth date cannot be in the future.');
    }
    return (day, null);
  }

  void _save() {
    final (birth, error) = _read();
    if (birth == null) return setState(() => _error = error);
    final settings = ref.read(settingsProvider);
    var years = settings.lifeYears;
    if (widget.withYears) {
      final typed = int.tryParse(_value('Years to show').trim());
      if (typed == null || typed < 1 || typed > 120) {
        return setState(() => _error = 'Years to show must be from 1 to 120.');
      }
      years = typed;
    }
    try {
      ref
          .read(settingsRepoProvider)
          .save(
            settings.copyWith(birthDate: birth, lifeYears: years),
            message: birth == settings.birthDate
                ? 'Changed the years of life shown'
                : 'Set the birth date',
          );
    } catch (error) {
      return setState(() => _error = 'This could not be saved. $error');
    }
    _typed.clear();
    widget.onSaved?.call();
  }

  Widget _box(String label) => Field(
    label: label,
    child: TextInput(
      initialValue: _value(label),
      keyboardType: TextInputType.number,
      onChanged: (text) {
        _typed[label] = text;
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _save(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final boxes = switch (order) {
      DateOrder.dmy => ['Day', 'Month', 'Year'],
      DateOrder.mdy => ['Month', 'Day', 'Year'],
      DateOrder.ymd => ['Year', 'Month', 'Day'],
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('Birth date', style: body(context, weight: FontWeight.w700)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [for (final b in boxes) Expanded(child: _box(b))],
        ),
        if (widget.withYears) _box('Years to show'),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(_error!, style: body(context, weight: FontWeight.w700)),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn('Save', primary: true, onPressed: _save),
        ),
      ],
    );
  }
}
