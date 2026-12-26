import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'compare_block.dart';
import 'gym_data.dart';

/// Today: how the latest session went against the one before.
class GymTodayBlock extends ConsumerWidget {
  const GymTodayBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(gymSessionsProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final today = ref.watch(todayProvider);
    final latest = sessions.firstOrNull;
    final earlier = latest == null ? null : previousOf(sessions, latest);
    final muted = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    String when() => sessionDay(latest!) == today
        ? 'today'
        : dateText(sessionDay(latest), order);
    return Block(
      title: 'Gym progress',
      trailing: Text(
        '${fmt(sessions.length)} '
        '${sessions.length == 1 ? 'session' : 'sessions'}',
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (latest == null)
            const Empty('No gym sessions logged yet.')
          else ...[
            Text(
              '${workoutName(latest.name)} · ${when()}'
              '${earlier == null ? '' : ' vs the session before'}',
              style: muted,
            ),
            if (earlier == null)
              Text(
                'There is no earlier session of this workout to compare with '
                'yet.',
                style: muted,
              )
            else
              ComparisonRows(latest: latest, earlier: earlier, limit: 3),
            if (earlier != null && latest.exercises.length > 3)
              MoreLine(latest.exercises.length - 3),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Open training program',
              small: true,
              onPressed: () => goTo(context, 'gym'),
            ),
          ),
        ],
      ),
    );
  }
}
