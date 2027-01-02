import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/repeats.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';
import '../../shell/module.dart';
import 'agenda_block.dart';
import 'calendar_page.dart';
import 'event_editor.dart';
import 'feeds.dart';

class CalendarModule extends FeatureModule {
  const CalendarModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'calendar',
      title: 'Calendar',
      icon: Icons.calendar_month_outlined,
      group: NavGroup.plan,
      builder: _page,
    ),
  ];

  static Widget _page(BuildContext context) => const CalendarPage();

  @override
  List<Notice> notices(Ref ref, Day day) {
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final from = day.at(0), to = day.addDays(1).at(0);
    return [
      // The next day too, for what starts just after midnight.
      for (final event in eventsBetween(
        ref.watch(allEventsProvider),
        from,
        day.addDays(2).at(0),
      ))
        if (event.isAllDay) ...[
          // Subscribed calendars are full of days that need nothing done.
          if (!isFromFeed(event) && Day.of(event.start) == day)
            Notice(
              id: 'event ${event.id} ${event.start.toUtc()}',
              kind: NoticeKind.events,
              title: event.title.trim().isEmpty
                  ? 'Untitled event'
                  : event.title,
              text:
                  'Today'
                  '${event.notes.isEmpty ? '' : ' · ${event.notes.split('\n').first}'}',
              at: day.at(allDayHour),
              until: to,
              pageId: 'calendar',
              args: event,
            ),
        ] else if (event.start.subtract(const Duration(minutes: 10))
            case final at when !at.isBefore(from) && at.isBefore(to))
          Notice(
            id: 'event ${event.id} ${event.start.toUtc()}',
            kind: NoticeKind.events,
            title: event.title.trim().isEmpty ? 'Untitled event' : event.title,
            text:
                'Starts at ${formatTime(event.start, time24: time24)}'
                '${event.notes.isEmpty ? '' : ' · ${event.notes.split('\n').first}'}',
            at: at,
            until: event.end.isAfter(event.start)
                ? event.end
                : event.start.add(const Duration(minutes: 30)),
            pageId: 'calendar',
            args: event,
          ),
    ];
  }

  @override
  void wake(WidgetRef ref) => ref.read(feedStatesProvider.notifier).refresh();

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'agenda', title: 'Agenda', builder: _agenda),
  ];

  static Widget _agenda(BuildContext context) => const AgendaBlock();

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('New event', query))
      SearchHit.run(
        kind: SearchHit.actions,
        title: 'New event',
        onOpen: (context) async {
          final container = ProviderScope.containerOf(context, listen: false);
          final now = container.read(clockProvider).now();
          final change = await editEvent(context, newEvent(now));
          if (change case EventSaved(:final event)) {
            event.tags.forEach(
              container.read(calendarLookProvider.notifier).reveal,
            );
          }
        },
      ),
    if (query.isNotEmpty) ..._events(ref, query),
  ];

  /// Coming events first, the next one on top; then past ones, newest first.
  Iterable<SearchHit> _events(Ref ref, String query) {
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    final start = ref.watch(todayProvider).at(0);
    final found = [
      for (final event in ref.watch(allEventsProvider))
        if (textMatches(event.title, query) || textMatches(event.notes, query))
          // A repeating event is there once, with its next date.
          event.repeat == null ? event : nextDate(event, start) ?? event,
    ]..sort(RecordTypes.calEvent.compare);
    final coming = found.where((e) => !e.end.isBefore(start)).toList();
    final past = found.where((e) => e.end.isBefore(start)).toList();
    return [
      for (final event in coming.followedBy(past.reversed))
        SearchHit(
          kind: 'Events',
          title: event.title.trim().isEmpty ? 'Untitled event' : event.title,
          sub:
              '${formatDate(Day.of(event.start), order)} · '
              '${event.isAllDay ? 'All day' : formatTime(event.start, time24: time24)}',
          pageId: 'calendar',
          args: event,
        ),
    ];
  }
}
