import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/tick_guard.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../calendar/day_plan.dart';
import 'todo_list.dart';

/// `45 min`, `1 h 20 min`
String formatMinutes(int minutes) => [
  if (minutes >= 60) '${full(minutes ~/ 60)} h',
  if (minutes < 60 || minutes % 60 > 0) '${minutes % 60} min',
].join(' ');

/// Today's list: tasks and reviews that fit in the time the user has.
class TodoBlock extends ConsumerStatefulWidget {
  const TodoBlock({super.key});

  @override
  ConsumerState<TodoBlock> createState() => _TodoBlockState();
}

class _TodoBlockState extends ConsumerState<TodoBlock> {
  static const _most = 8;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(queueOnTodayProvider);
    final later = ref.watch(notTodayProvider);
    final budget = ref.watch(timeBudgetProvider);
    final items = todoItems(
      today: ref.watch(todayProvider),
      tasks: ref.watch(tasksProvider),
      queue: queue,
      topics: ref.watch(topicsProvider),
      habitsLeft: ref.watch(habitsLeftProvider),
    );
    bool isLater(TodoItem item) => !item.done && later.contains(item.id);
    final putOff = items.where(isLater).length;
    final fitted = FittedTodo(
      items.where((item) => !isLater(item)).toList(),
      budget,
    );
    final shown = _all ? fitted.shown : fitted.shown.take(_most).toList();
    final hidden = fitted.shown.length - shown.length;
    final style = ref.watch(settingsProvider.select((s) => s.planningStyle));
    final mute = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Block(
      title: "Today's list",
      trailing: fitted.minutes > 0
          ? Text('${formatMinutes(fitted.minutes)} left')
          : queue != null && items.isNotEmpty && fitted.left + putOff == 0
          ? const Text('all done')
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (style == PlanningStyle.list) const _FixedLine(),
          Field(
            label: 'Time I have today',
            child: Seg(
              options: TimeBudget.options,
              value: budget,
              onChanged: (minutes) => tryWrite(
                context,
                () => ref.read(timeBudgetProvider.notifier).choose(minutes),
              ),
            ),
          ),
          if (shown.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in shown)
                  _TodoRow(item, key: ValueKey(item.id)),
              ],
            ),
          if (queue == null)
            Text('Looking up your reviews', style: mute)
          else if (fitted.shown.isEmpty && fitted.left + putOff == 0)
            const Empty('Nothing on the list for today.'),
          if (hidden > 0)
            _Below(
              child: Btn(
                'Show ${full(hidden)} more',
                small: true,
                onPressed: () => setState(() => _all = true),
              ),
            ),
          if (fitted.left > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                fitted.left == 1
                    ? "1 more doesn't fit in ${formatMinutes(budget!)}, so it "
                          'moves to tomorrow'
                    : "${full(fitted.left)} more don't fit in "
                          '${formatMinutes(budget!)}, so they move to tomorrow',
                style: mute,
              ),
            ),
          if (putOff > 0)
            _Below(
              child: Btn(
                'Bring back ${full(putOff)} moved to tomorrow',
                small: true,
                onPressed: () => tryWrite(
                  context,
                  ref.read(notTodayProvider.notifier).bringBack,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Below extends StatelessWidget {
  const _Below({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Align(alignment: Alignment.centerLeft, child: child),
  );
}

/// Classes and other fixed events, on one line because this planning style
/// has no timeline.
class _FixedLine extends ConsumerWidget {
  const _FixedLine();

  static const _most = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final fixed = [
      for (final item in ref.watch(
        dayPlanProvider(today).select((plan) => plan.items),
      ))
        if (switch (item) {
          PlannedEvent() => true,
          PlannedBlock(:final category) =>
            category == Category.classes || category == Category.personal,
          PlannedReview() => false,
        })
          item,
    ];
    if (fixed.isEmpty) return const SizedBox.shrink();
    String describe(PlanItem item) {
      final time = item.start.isBefore(today.at(0))
          ? 'until ${formatTime(item.end, time24: time24)}'
          : formatTime(item.start, time24: time24);
      final title = item.title.trim();
      return '$time ${title.isEmpty ? 'Untitled' : title}';
    }

    final more = fixed.length - _most;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        'Fixed today: ${[...fixed.take(_most).map(describe), if (more > 0) '$more more'].join(' · ')}',
        style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
      ),
    );
  }
}

const _methodNames = {
  ReviewMethod.blurt: 'write it down',
  ReviewMethod.quiz: 'quiz',
  ReviewMethod.notes: 're-read notes',
  ReviewMethod.rate: 'just rate it',
};

class _TodoRow extends ConsumerWidget {
  const _TodoRow(this.item, {super.key});

  final TodoItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = this.item;
    final time = formatMinutes(item.minutes);
    switch (item) {
      case TaskTodo(:final task):
        final today = ref.watch(todayProvider);
        final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
        final title = task.title.trim().isEmpty ? 'Untitled task' : task.title;
        final late = !item.done && task.due!.compareTo(today) < 0;
        return CheckRow(
          value: item.done,
          strike: true,
          text: title,
          sub: late ? '$time · due ${formatShortDay(task.due!, order)}' : time,
          onChanged: (done) =>
              tryWrite(context, () => setTaskDone(ref, task, done)),
          onTap: () => goTo(context, 'planner', args: task),
          trailing: _Side('Task', title: title, id: item.done ? null : item.id),
        );
      case CardsTodo(:final count):
        final title =
            'Review ${full(count)} ${count == 1 ? 'flashcard' : 'flashcards'}';
        return ListRow(
          leading: const _RowIcon(Icons.replay_outlined),
          text: title,
          sub: time,
          onTap: () => goTo(context, 'review', args: ItemKind.card),
          trailing: _Side('Review', title: title, id: item.id),
        );
      case TopicTodo(:final topic, :final method):
        final title = 'Revisit ${topic.name}';
        return ListRow(
          leading: const _RowIcon(Icons.replay_outlined),
          text: title,
          sub: [time, ?_methodNames[method]].join(' · '),
          onTap: () => goTo(context, 'review', args: [topic]),
          trailing: _Side('Review', title: title, id: item.id),
        );
      case HabitsTodo(:final count):
        final title =
            '${full(count)} ${count == 1 ? 'habit' : 'habits'} left today';
        return ListRow(
          leading: const _RowIcon(Icons.repeat_outlined),
          text: title,
          sub: time,
          onTap: () => goTo(context, 'habits'),
          trailing: _Side('Habit', title: title, id: item.id),
        );
    }
  }
}

/// Stands where tasks have their checkbox: what this row is about is done on
/// another page.
class _RowIcon extends StatelessWidget {
  const _RowIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 26,
    child: Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: Icon(icon, size: 20, color: BorrdTheme.of(context).mute),
    ),
  );
}

/// One for the whole list, since the rows change places.
final _putOffGuard = Provider<TickGuard>((ref) {
  final guard = TickGuard();
  ref.onDispose(guard.dispose);
  return guard;
});

/// The kind of an item, and the button that puts it off.
class _Side extends ConsumerWidget {
  const _Side(this.kind, {required this.title, required this.id});

  final String kind, title;

  /// Null for a finished item, which cannot be put off.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = this.id;
    void putOff() {
      if (!ref.read(_putOffGuard).take()) return;
      tryWrite(context, () => ref.read(notTodayProvider.notifier).putOff(id!));
    }

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChipLabel(kind),
        if (id != null)
          Semantics(
            container: true,
            button: true,
            label: 'Not today: $title',
            onTap: putOff,
            excludeSemantics: true,
            child: Btn('Not today', small: true, onPressed: putOff),
          ),
      ],
    );
  }
}
