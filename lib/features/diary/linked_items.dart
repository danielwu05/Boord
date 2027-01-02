import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../ui/ui.dart';
import '../calendar/feeds.dart';

/// The study sessions and events of [day].
class LinkedItems extends ConsumerWidget {
  const LinkedItems({super.key, required this.day});

  final Day day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = day.at(0), end = day.addDays(1).at(0);
    final sessions = [
      for (final session in ref.watch(studySessionsProvider))
        if (Day.of(session.at) == day) session,
    ];
    // Also events that began on an earlier day and go on.
    final events = [
      for (final event in ref.watch(allEventsProvider))
        if (Day.of(event.start) == day ||
            event.start.isBefore(end) && event.end.isAfter(start))
          event,
    ];
    if (sessions.isEmpty && events.isEmpty) {
      return const Empty('No study sessions or events on this day.');
    }
    final topics = ref.watch(topicsProvider);
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));

    String timeText(DateTime at) =>
        at.isBefore(start) ? 'Earlier' : formatTime(at, time24: time24);
    final times = [
      for (final event in events) timeText(event.start),
      for (final session in sessions) timeText(session.at),
    ];
    Widget time(DateTime at) => ColumnText(timeText(at), among: times);
    final rows = <(DateTime, Widget)>[
      for (final event in events)
        (
          event.start,
          ListRow(
            leading: time(event.start),
            text: event.title.isEmpty ? 'Event without a title' : event.title,
            onTap: () => goTo(context, 'calendar', args: event),
          ),
        ),
      for (final session in sessions)
        (
          session.at,
          ListRow(
            leading: time(session.at),
            text:
                'Studied '
                '${topics.byId(session.topicId)?.name ?? 'a deleted topic'}',
            trailing: Text('${full(session.minutes)} min'),
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '${_count(sessions.length, 'study session')}, '
            '${_count(events.length, 'event')}',
          ),
        ),
        for (final (_, row) in rows) row,
      ],
    );
  }

  static String _count(int n, String name) =>
      '${full(n)} $name${n == 1 ? '' : 's'}';
}
