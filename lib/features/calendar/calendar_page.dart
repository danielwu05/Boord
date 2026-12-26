import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_text.dart';
import 'day_view.dart';
import 'event_editor.dart';
import 'month_view.dart';
import 'plan_chips.dart';
import 'week_view.dart';

enum CalendarView { day, week, month }

/// How the calendar is shown, kept until the app closes.
final calendarLookProvider = NotifierProvider<CalendarLook, CalendarLookState>(
  CalendarLook.new,
);

/// [off] has the categories that are filtered out.
typedef CalendarLookState = ({CalendarView view, Set<Category> off});

class CalendarLook extends Notifier<CalendarLookState> {
  @override
  CalendarLookState build() => (view: CalendarView.week, off: const {});

  void show(CalendarView view) => state = (view: view, off: state.off);

  void toggle(Category category) => state = (
    view: state.view,
    off: state.off.contains(category)
        ? state.off.difference({category})
        : {...state.off, category},
  );

  void showAll() => state = (view: state.view, off: const {});
}

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  /// Null follows today.
  Day? _chosen;
  CalEvent? _deleted;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final event = argsOf<CalEvent>(context);
    _chosen =
        argsOf<Day>(context) ?? (event == null ? null : Day.of(event.start));
    if (_chosen == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(calendarLookProvider.notifier).show(CalendarView.day);
      if (event != null &&
          ref.read(calEventRepoProvider).get(event.id) != null) {
        _edit(event);
      }
    });
  }

  void _open(Day day) {
    setState(() => _chosen = day);
    ref.read(calendarLookProvider.notifier).show(CalendarView.day);
  }

  Future<void> _edit(CalEvent event) async {
    final change = await editEvent(context, event);
    if (!mounted || change == null) return;
    setState(() {
      switch (change) {
        case EventSaved(:final event):
          _deleted = null;
          final (first, last) = _range(ref.read(calendarLookProvider).view);
          final day = Day.of(event.start);
          if (day.compareTo(first) < 0 || day.compareTo(last) > 0) {
            _chosen = day;
          }
        case EventDeleted(:final event):
          _deleted = event;
      }
    });
  }

  void _add([DateTime? start]) {
    final now = ref.read(clockProvider).now();
    final (first, last) = _range(ref.read(calendarLookProvider).view);
    final today = ref.read(todayProvider);
    if (start == null &&
        (today.compareTo(first) < 0 || today.compareTo(last) > 0)) {
      start = first.at(9);
    }
    _edit(newEvent(now, start: start));
  }

  void _undoDelete() {
    final event = _deleted!;
    ref
        .read(calEventRepoProvider)
        .save(event, message: 'Restored the event "${event.title}"');
    setState(() => _deleted = null);
  }

  /// The first and last day that [view] shows.
  (Day, Day) _range(CalendarView view) {
    final Day day = _chosen ?? ref.read(todayProvider);
    switch (view) {
      case CalendarView.day:
        return (day, day);
      case CalendarView.week:
        final first = ScreenSize.of(context) == ScreenSize.phone
            ? day
            : startOfWeek(day, ref.read(settingsProvider).weekStart);
        return (first, first.addDays(6));
      case CalendarView.month:
        return (Day(day.year, day.month, 1), Day(day.year, day.month + 1, 0));
    }
  }

  void _step(CalendarView view, int by) {
    final Day day = _chosen ?? ref.read(todayProvider);
    setState(
      () => _chosen = switch (view) {
        CalendarView.day => day.addDays(by),
        CalendarView.week => day.addDays(7 * by),
        CalendarView.month => Day(day.year, day.month + by, 1),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final (:view, :off) = ref.watch(calendarLookProvider);
    final look = ref.read(calendarLookProvider.notifier);
    final today = ref.watch(todayProvider);
    // For _range.
    ref.watch(settingsProvider.select((s) => s.weekStart));
    final (first, last) = _range(view);
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Calendar',
          actions: [
            Seg<CalendarView>(
              options: const [
                (CalendarView.day, 'Day'),
                (CalendarView.week, 'Week'),
                (CalendarView.month, 'Month'),
              ],
              value: view,
              onChanged: look.show,
            ),
            Btn('Schedule', onPressed: () => goTo(context, 'schedule')),
            Btn('Event', icon: Icons.add, primary: true, onPressed: _add),
          ],
        ),
        _Filters(off: off, onToggle: look.toggle, onAll: look.showAll),
        const SizedBox(height: 16),
        if (_deleted case final event?) ...[
          _UndoBar(
            text: 'Deleted "${event.title}".',
            onUndo: _undoDelete,
            onClose: () => setState(() => _deleted = null),
          ),
          const SizedBox(height: 12),
        ],
        _Period(
          title: _title(view, first, last, today),
          unit: view.name,
          onStep: (by) => _step(view, by),
          onToday: today.compareTo(first) >= 0 && today.compareTo(last) <= 0
              ? null
              : () => setState(() => _chosen = null),
        ),
        const SizedBox(height: 10),
        switch (view) {
          CalendarView.day => DayView(
            key: ValueKey(first),
            day: first,
            off: off,
            onEvent: _edit,
            onAdd: _add,
          ),
          CalendarView.week when phone => AgendaView(
            first: first,
            off: off,
            onEvent: _edit,
            onDay: _open,
          ),
          CalendarView.week => WeekView(
            first: first,
            off: off,
            onEvent: _edit,
            onDay: _open,
          ),
          CalendarView.month => MonthView(day: first, off: off, onDay: _open),
        },
        const SizedBox(height: 12),
        const _Legend(),
      ],
    );
  }

  String _title(CalendarView view, Day first, Day last, Day today) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    String year(Day day) => day.year == today.year ? '' : ' ${day.year}';
    return switch (view) {
      CalendarView.day => '${formatLongDay(first, order)}${year(first)}',
      CalendarView.week =>
        '${formatShortDay(first, order)} – '
            '${formatShortDay(last, order)}${year(last)}',
      CalendarView.month => DateFormat('MMMM y').format(first.at(12)),
    };
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.off,
    required this.onToggle,
    required this.onAll,
  });

  final Set<Category> off;
  final ValueChanged<Category> onToggle;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final pills = [
      for (final MapEntry(key: category, value: name) in filterNames.entries)
        TagPill(
          name,
          selected: !off.contains(category),
          onTap: () => onToggle(category),
        ),
    ];
    final all = Btn(
      'Show all',
      small: true,
      onPressed: off.isEmpty ? null : onAll,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Show in calendar',
      child: ScreenSize.of(context) != ScreenSize.phone
          ? Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [...pills, all],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (var i = 0; i < pills.length; i += 2)
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(child: pills[i]),
                      Expanded(child: pills[i + 1]),
                    ],
                  ),
                all,
              ],
            ),
    );
  }
}

/// What is shown, with buttons to go back and forth.
class _Period extends StatelessWidget {
  const _Period({
    required this.title,
    required this.unit,
    required this.onStep,
    required this.onToday,
  });

  final String title, unit;
  final ValueChanged<int> onStep;

  /// Null while today is shown.
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final back = onToday;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconBtn(
          Icons.chevron_left,
          label: 'Previous $unit',
          onPressed: () => onStep(-1),
        ),
        IconBtn(
          Icons.chevron_right,
          label: 'Next $unit',
          onPressed: () => onStep(1),
        ),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            style: display(context, size: 16.8, weight: FontWeight.w700),
          ),
        ),
        if (back != null) Btn('Back to today', small: true, onPressed: back),
      ],
    );
  }
}

class _UndoBar extends StatelessWidget {
  const _UndoBar({
    required this.text,
    required this.onUndo,
    required this.onClose,
  });

  final String text;
  final VoidCallback onUndo, onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Framed(
      color: tokens.fill,
      borderColor: tokens.line,
      borderWidth: 1,
      radius: tokens.r2,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        spacing: 8,
        children: [
          Expanded(child: Semantics(liveRegion: true, child: Text(text))),
          Btn('Undo', small: true, onPressed: onUndo),
          IconBtn(
            Icons.close,
            small: true,
            label: 'Dismiss',
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final style = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    Widget entry(Widget chip, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        chip,
        Flexible(child: Text(text, style: style)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        entry(
          const EventChip(text: 'dashed', review: true),
          'reviews placed by the scheduler',
        ),
        entry(const EventChip(text: 'solid'), 'your events'),
        entry(const WeeklyChip(text: 'filled'), 'your weekly schedule'),
      ],
    );
  }
}
