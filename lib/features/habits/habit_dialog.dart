import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/confirm.dart';
import '../../shell/undo.dart';
import '../../shell/unsaved.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'habit_data.dart';
import '../../core/streak.dart';

/// Adds a habit, or changes or deletes [habit].
Future<void> openHabitDialog(BuildContext context, [Habit? habit]) async {
  final name = TextEditingController(text: habit?.name);
  final unwatch = watchUnsaved(
    context,
    () => name.text.trim() != (habit?.name ?? ''),
  );
  while (true) {
    final done = await showBorrdDialog<bool>(
      context,
      title: habit?.name ?? 'New habit',
      builder: (_) => HabitForm(habit: habit, name: name),
    );
    if (done == true || name.text.trim() == (habit?.name ?? '')) break;
    // It was closed with a name that is not saved.
    if (!context.mounted) break;
    final discard = await confirm(
      context,
      title: 'Discard the name you typed?',
      text: '"${name.text.trim()}" is not saved yet.',
      action: 'Discard',
    );
    if (discard || !context.mounted) break;
  }
  unwatch();
  // The dialog still shows the text while it closes.
  Future.delayed(const Duration(seconds: 1), name.dispose);
}

/// What [openHabitDialog] shows. It closes with true once it is finished.
class HabitForm extends ConsumerStatefulWidget {
  const HabitForm({super.key, this.habit, required this.name});

  final Habit? habit;
  final TextEditingController name;

  @override
  ConsumerState<HabitForm> createState() => _HabitFormState();
}

class _HabitFormState extends ConsumerState<HabitForm> {
  String? _problem;

  void _save() {
    final name = widget.name.text.trim();
    if (name.isEmpty) return setState(() => _problem = 'Write a name.');
    try {
      if (widget.habit case final habit?) {
        if (ref.read(habitRepoProvider).get(habit.id) == null) {
          return setState(
            () => _problem =
                'This habit was deleted, so it was not saved. What you typed '
                'is still here.',
          );
        }
        ref
            .read(habitRepoProvider)
            .save(
              habit.copyWith(name: name),
              base: habit,
              message: 'Renamed the habit "${habit.name}" to "$name"',
            );
      } else {
        addHabit(ref.read(reposProvider), name);
      }
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    Navigator.pop(context, true);
  }

  Future<void> _delete(Habit habit) async {
    final count = ref.read(doneDaysProvider(habit.id)).length;
    if (count > 0) {
      final sure = await confirm(
        context,
        title: 'Delete "${habit.name}"?',
        text: 'Its history of ${days(count)} is deleted with it.',
        action: 'Delete',
      );
      if (!sure || !mounted) return;
    }
    final newest = ref.read(habitRepoProvider).get(habit.id);
    if (newest != null) {
      final repos = ref.read(reposProvider);
      final List<HabitCheck> checks;
      try {
        checks = deleteHabit(repos, newest);
      } catch (e) {
        return setState(() => _problem = 'This could not be deleted. $e');
      }
      showUndo(
        context,
        'Deleted "${newest.name}"',
        () => restoreHabit(repos, newest, checks),
      );
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final habit = widget.habit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (habit != null) _Numbers(habit),
        Field(
          label: 'Name',
          child: TextInput(
            controller: widget.name,
            hint: 'Read for 20 minutes',
            autofocus: habit == null,
            onSubmitted: (_) => _save(),
          ),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              habit == null ? 'Add habit' : 'Save',
              primary: true,
              onPressed: _save,
            ),
            if (habit != null)
              Btn('Delete habit', onPressed: () => _delete(habit)),
          ],
        ),
      ],
    );
  }
}

class _Numbers extends ConsumerWidget {
  const _Numbers(this.habit);

  final Habit habit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = ref.watch(doneDaysProvider(habit.id));
    final streak = currentStreak(done, ref.watch(todayProvider));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        done.isEmpty
            ? 'Not ticked on any day yet.'
            : 'Streak ${days(streak)} · best ${days(bestStreak(done))} · '
                  'done on ${days(done.length)}',
        style: body(context, size: 14.4, color: BorrdTheme.of(context).mute),
      ),
    );
  }
}

Future<void> openReorderDialog(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Reorder habits',
  builder: (_) => const ReorderHabits(),
);

/// The habits with a grip to drag and buttons to move them. Each move is saved
/// at once.
class ReorderHabits extends ConsumerWidget {
  const ReorderHabits({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(habitsProvider);
    final tokens = BorrdTheme.of(context);
    void move(int from, int to) => tryWrite(
      context,
      () => moveHabit(ref.read(reposProvider), habits[from].id, to),
    );
    return ReorderableList(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: habits.length,
      onReorderItem: move,
      proxyDecorator: (child, _, _) => Framed(
        color: tokens.fill2,
        radius: tokens.r2,
        child: DefaultTextStyle(style: body(context), child: child),
      ),
      itemBuilder: (context, i) => Row(
        key: ValueKey(habits[i].id),
        spacing: 8,
        children: [
          ExcludeSemantics(
            child: ReorderableDragStartListener(
              index: i,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.drag_indicator, color: tokens.mute),
                ),
              ),
            ),
          ),
          Expanded(child: Text(habits[i].name)),
          IconBtn(
            Icons.arrow_upward,
            label: 'Move ${habits[i].name} up',
            onPressed: i == 0 ? null : () => move(i, i - 1),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: IconBtn(
              Icons.arrow_downward,
              label: 'Move ${habits[i].name} down',
              onPressed: i == habits.length - 1 ? null : () => move(i, i + 1),
            ),
          ),
        ],
      ),
    );
  }
}
