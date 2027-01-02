import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repeats.dart';
import '../../data/repo.dart';
import '../../shell/edit_tags.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/new_tag.dart';
import '../../shell/page_top.dart';
import '../../shell/tags.dart';
import '../../shell/try_write.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'calendar_files.dart';
import 'calendar_size.dart';
import 'calendar_text.dart';
import 'day_view.dart';
import 'event_editor.dart';
import 'feeds.dart';
import 'month_view.dart';
import 'week_view.dart';

enum CalendarView { day, week, month }

/// How the calendar is shown, kept until the app closes.
final calendarLookProvider = NotifierProvider<CalendarLook, CalendarLookState>(
  CalendarLook.new,
);

/// [off] has the ids of the tags that are filtered out.
typedef CalendarLookState = ({CalendarView view, Set<String> off});

class CalendarLook extends Notifier<CalendarLookState> {
  @override
  CalendarLookState build() => (view: CalendarView.week, off: const {});

  void show(CalendarView view) => state = (view: view, off: state.off);

  void toggle(String tag) => state = (
    view: state.view,
    off: state.off.contains(tag)
        ? state.off.difference({tag})
        : {...state.off, tag},
  );

  /// Turns a tag back on, for something that was just given it.
  void reveal(String tag) {
    if (state.off.contains(tag)) toggle(tag);
  }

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
          (isFromFeed(event) ||
              ref.read(calEventRepoProvider).get(event.id) != null)) {
        _edit(event);
      }
    });
  }

  void _open(Day day) {
    setState(() => _chosen = day);
    ref.read(calendarLookProvider.notifier).show(CalendarView.day);
  }

  Future<void> _edit(CalEvent event) async {
    if (isFromFeed(event)) return showFeedEvent(context, event);
    final repo = ref.read(calEventRepoProvider);
    final change = await editEvent(context, event);
    if (!mounted) return;
    switch (change) {
      case null:
        break;
      case EventSaved(event: final saved):
        for (final tag in saved.tags) {
          if (event.id.isEmpty || !event.tags.contains(tag)) {
            ref.read(calendarLookProvider.notifier).reveal(tag);
          }
        }
        final (first, last) = _range(ref.read(calendarLookProvider).view);
        final shown = eventsBetween(
          [saved],
          first.at(0),
          last.addDays(1).at(0),
        );
        if (shown.isEmpty) {
          setState(() => _chosen = Day.of(saved.start));
        }
      case DateDeleted(event: final series, :final day):
        showUndo(context, 'Deleted one date of "${series.title}"', () {
          final now = repo.get(series.id);
          if (now == null || !now.skipped.contains(day)) {
            throw _Changed(series.title);
          }
          repo.save(
            now.copyWith(
              skipped: [
                for (final other in now.skipped)
                  if (other != day) other,
              ],
            ),
            base: now,
            message: 'Restored one date of the event "${series.title}"',
          );
        });
      case EventDeleted(event: final deleted):
        showUndo(context, 'Deleted "${deleted.title}"', () {
          // Another device may have brought it back with other changes.
          if (repo.get(deleted.id) != null) throw _Changed(deleted.title);
          // Without a base, so that it returns whole.
          repo.save(deleted, message: 'Restored the event "${deleted.title}"');
        });
    }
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
    final (:view, off: chosen) = ref.watch(calendarLookProvider);
    final tags = ref.watch(tagsProvider);
    // A deleted tag has no button to show its events again.
    final off = {
      for (final one in chosen)
        if (tags.byId(one) != null) one,
    };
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
            Btn('Files', onPressed: () => showCalendarFiles(context, off)),
            Btn('Schedule', onPressed: () => goTo(context, 'schedule')),
            Btn('Event', icon: Icons.add, primary: true, onPressed: _add),
          ],
        ),
        _Filters(
          tags: tags,
          off: off,
          onToggle: look.toggle,
          onAll: look.showAll,
        ),
        const SizedBox(height: 16),
        _Period(
          title: _title(view, first, last, today),
          unit: view.name,
          onStep: (by) => _step(view, by),
          onToday: today.compareTo(first) >= 0 && today.compareTo(last) <= 0
              ? null
              : () => setState(() => _chosen = null),
        ),
        const SizedBox(height: 10),
        CalendarScale(
          child: switch (view) {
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
        ),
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

/// Why Undo leaves an event as it is. The Undo bar shows it.
class _Changed implements Exception {
  const _Changed(this.title);

  final String title;

  @override
  String toString() => '"$title" was changed since.';
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.tags,
    required this.off,
    required this.onToggle,
    required this.onAll,
  });

  final List<Tag> tags;
  final Set<String> off;
  final ValueChanged<String> onToggle;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: 'Show in calendar',
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final tag in tags)
          TagPill(
            tag.name,
            dotColor: tagColor(tag),
            selected: !off.contains(tag.id),
            onTap: () => onToggle(tag.id),
          ),
        const NewTag(),
        const EditTagsPill(),
        if (tags.isNotEmpty)
          Btn('Show all', small: true, onPressed: off.isEmpty ? null : onAll),
      ],
    ),
  );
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
        const _Size(),
      ],
    );
  }
}

/// Makes the calendar larger or smaller.
class _Size extends ConsumerWidget {
  const _Size();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(calendarSizeProvider);
    final change = ref.read(calendarSizeProvider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        IconBtn(
          Icons.zoom_out,
          label: 'Smaller calendar',
          onPressed: change.canShrink
              ? () => tryWrite(context, change.shrink)
              : null,
        ),
        Semantics(
          liveRegion: true,
          label: 'Calendar size $size%',
          excludeSemantics: true,
          child: Text('$size%', style: body(context, size: 14.4)),
        ),
        IconBtn(
          Icons.zoom_in,
          label: 'Larger calendar',
          onPressed: change.canGrow
              ? () => tryWrite(context, change.grow)
              : null,
        ),
      ],
    );
  }
}
