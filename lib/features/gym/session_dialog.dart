import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'exercise_rows.dart';
import 'gym_data.dart';
import 'gym_state.dart';

/// Logs a new session, or shows and edits [session].
Future<void> showSessionDialog(BuildContext context, [GymSession? session]) =>
    showBorrdDialog<void>(
      context,
      title: session == null ? 'Log session' : 'Gym session',
      builder: (context) => SessionForm(session: session),
    );

class SessionForm extends ConsumerStatefulWidget {
  const SessionForm({super.key, this.session});

  final GymSession? session;

  @override
  ConsumerState<SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends ConsumerState<SessionForm> {
  late final String _key = 'session:${widget.session?.id ?? ''}';
  late Draft _draft;
  late bool _restored;
  String? _error;

  /// A workout picked while there is typed input that it would replace.
  int? _asked;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    final kept = ref.read(gymDraftsProvider)[_key];
    _restored = kept != null;
    _draft = kept ?? _fresh();
  }

  Draft _fresh() {
    final session = widget.session;
    if (session != null) {
      return Draft(
        name: session.name,
        rows: [for (final e in session.exercises) RowText.of(e)],
        base: session,
        day: sessionDay(session),
      );
    }
    final draft = Draft(name: '', rows: [], day: ref.read(todayProvider));
    _fill(draft, draft.day!.weekday);
    return draft;
  }

  /// Fills [draft] from the program of [weekday].
  void _fill(Draft draft, int weekday) {
    final program = ref.read(gymProgramProvider)[weekday];
    final training = isTraining(program);
    draft
      ..programDay = training ? weekday : null
      ..name = training ? workoutName(program.name) : ''
      ..rows = training
          ? [for (final e in program.exercises) RowText.of(e)]
          : [RowText()];
    draft.seed = draft.text;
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
      _asked = null;
      _error = null;
      _version++;
    });
  }

  void _moveDay(int by) {
    _draft.day = _draft.day!.addDays(by);
    // A new session follows the weekday, unless something was typed or picked.
    if (widget.session == null && !_draft.typed && !_draft.picked) {
      _fill(_draft, _draft.day!.weekday);
      _version++;
    }
    _changed();
  }

  void _pick(int weekday) {
    if (_draft.typed) return setState(() => _asked = weekday);
    _replace(weekday);
  }

  void _replace(int weekday) {
    _asked = null;
    _draft.picked = true;
    _fill(_draft, weekday);
    _version++;
    _changed();
  }

  void _save() {
    final (exercises, error) = readRows(_draft.rows);
    if (exercises == null) return setState(() => _error = error);
    if (exercises.isEmpty) {
      return setState(() => _error = 'Add at least one exercise.');
    }
    final base = _draft.base as GymSession?;
    final day = _draft.day!;
    final DateTime at;
    if (base != null && day == sessionDay(base)) {
      at = base.at;
    } else if (day == ref.read(todayProvider)) {
      at = ref.read(clockProvider).now();
    } else {
      at = pastSessionTime(
        ref.read(gymSessionsProvider),
        day,
        except: base?.id,
      );
    }
    final name = workoutName(_draft.name.trim());
    try {
      ref
          .read(gymSessionRepoProvider)
          .save(
            GymSession(
              id: base?.id ?? '',
              at: at,
              name: name,
              exercises: exercises,
            ),
            base: base,
            message: base == null
                ? 'Logged a session: $name'
                : 'Changed a session: $name',
          );
    } catch (error) {
      return setState(
        () => _error = '${saveProblem(error)}. Your changes are still here.',
      );
    }
    ref.read(gymDraftsProvider.notifier).drop(_key);
    Navigator.pop(context);
  }

  void _delete() {
    final repo = ref.read(gymSessionRepoProvider);
    final session = repo.get(widget.session!.id);
    if (session != null) {
      final name = workoutName(session.name);
      try {
        repo.delete(session.id, message: 'Deleted a session: $name');
      } catch (error) {
        return setState(() => _error = 'This could not be deleted. $error');
      }
      showUndo(
        context,
        'Deleted a $name session.',
        () => repo.save(session, message: 'Restored a session: $name'),
      );
    }
    ref.read(gymDraftsProvider.notifier).drop(_key);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final today = ref.watch(todayProvider);
    final program = ref.watch(gymProgramProvider);
    final day = _draft.day!;
    final training = [
      for (final d in program)
        if (isTraining(d))
          (d.day, '${workoutName(d.name)} (${weekdayNames[d.day]})'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (_restored) RestoredNote(onDiscard: _discard),
        Row(
          spacing: 8,
          children: [
            IconBtn(
              Icons.chevron_left,
              label: 'Previous day',
              onPressed: () => _moveDay(-1),
            ),
            Expanded(
              child: Text(
                day == today
                    ? 'Today, ${dateText(day, order)}'
                    : dateText(day, order),
                textAlign: TextAlign.center,
                style: body(context),
              ),
            ),
            IconBtn(
              Icons.chevron_right,
              label: 'Next day',
              onPressed: day.compareTo(today) < 0 ? () => _moveDay(1) : null,
            ),
          ],
        ),
        if (widget.session == null && training.isNotEmpty)
          Field(
            label: 'Prefill from',
            child: SelectInput<int>(
              options: training,
              value: _draft.programDay,
              hint: 'No program',
              onChanged: _pick,
            ),
          ),
        if (_asked != null)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Replace what you typed?', style: body(context)),
              Btn('Replace', small: true, onPressed: () => _replace(_asked!)),
              Btn(
                'Keep it',
                small: true,
                onPressed: () => setState(() => _asked = null),
              ),
            ],
          ),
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
        ExerciseRows(
          key: ValueKey('rows $_version'),
          rows: _draft.rows,
          onChanged: _changed,
        ),
        if (_error != null) FormError(_error!),
        Btn('Save session', primary: true, onPressed: _save),
        if (widget.session != null)
          Btn('Delete session', icon: Icons.delete_outline, onPressed: _delete),
      ],
    );
  }
}
