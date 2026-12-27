import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../../shell/unsaved.dart';
import '../../ui/ui.dart';
import 'save_settings.dart';
import 'setting_seg.dart';

class RegionSection extends ConsumerWidget {
  const RegionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (weekStart, time24, dateFormat) = ref.watch(
      settingsProvider.select((s) => (s.weekStart, s.time24, s.dateFormat)),
    );
    // Its day cannot be taken for a month.
    final example = Day(2026, 12, 24);
    return Block(
      title: 'Name and region',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Field(label: 'Your name', child: _NameInput()),
          SettingSeg(
            label: 'Week starts on',
            options: const [
              (WeekStart.monday, 'Monday'),
              (WeekStart.sunday, 'Sunday'),
              (WeekStart.saturday, 'Saturday'),
            ],
            value: weekStart,
            onChanged: (value) => ref.changeSettings(
              'Changed the first day of the week',
              (s) => s.copyWith(weekStart: value),
            ),
          ),
          SettingSeg(
            label: 'Time format',
            options: const [(true, '24-hour'), (false, '12-hour')],
            value: time24,
            onChanged: (value) => ref.changeSettings(
              'Changed the time format to ${value ? 24 : 12}-hour',
              (s) => s.copyWith(time24: value),
            ),
          ),
          SettingSeg(
            label: 'Date format',
            options: [
              for (final order in DateOrder.values)
                (order, formatDate(example, order)),
            ],
            value: dateFormat,
            onChanged: (value) => ref.changeSettings(
              'Changed the date format',
              (s) => s.copyWith(dateFormat: value),
            ),
          ),
        ],
      ),
    );
  }
}

class _NameInput extends ConsumerStatefulWidget {
  const _NameInput();

  @override
  ConsumerState<_NameInput> createState() => _NameInputState();
}

class _NameInputState extends ConsumerState<_NameInput> {
  late final _repo = ref.read(settingsRepoProvider);
  late final _text = TextEditingController(
    text: ref.read(settingsProvider).userName,
  );
  final _focus = FocusNode();
  late final SaveSoon _saveSoon;
  Object? _problem;

  @override
  void initState() {
    super.initState();
    _saveSoon = SaveSoon(
      unsaved: ref.read(unsavedProvider),
      onProblem: (problem) {
        if (mounted && problem != _problem) setState(() => _problem = problem);
      },
    );
    _focus.addListener(() {
      if (!_focus.hasFocus) _saveSoon.flush();
    });
  }

  @override
  void dispose() {
    _saveSoon.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String text) {
    final name = text.trim();
    final repo = _repo;
    _saveSoon(
      () => saveSettings(
        repo,
        name.isEmpty ? 'Removed your name' : 'Changed your name',
        (s) => s.copyWith(userName: name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Follows changes from elsewhere, such as a restore, while not typing.
    ref.listen(settingsProvider.select((s) => s.userName), (_, name) {
      final isEditing = _focus.hasFocus || _saveSoon.isWaiting;
      if (!isEditing && _text.text.trim() != name) _text.text = name;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextInput(
          controller: _text,
          focusNode: _focus,
          hint: 'For the greeting on Today',
          onChanged: _changed,
          onSubmitted: (_) => _saveSoon.flush(),
        ),
        NotSaved(_problem),
      ],
    );
  }
}
