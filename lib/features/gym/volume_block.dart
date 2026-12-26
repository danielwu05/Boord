import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'draft_notice.dart';
import 'gym_data.dart';
import 'gym_state.dart';
import 'session_dialog.dart';

/// The weight lifted in the last sessions, which open from the list below.
class VolumeBlock extends ConsumerStatefulWidget {
  const VolumeBlock({super.key});

  @override
  ConsumerState<VolumeBlock> createState() => _VolumeBlockState();
}

class _VolumeBlockState extends ConsumerState<VolumeBlock> {
  static const _step = 8;
  int _shown = _step;

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(gymSessionsProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final drafts = ref.watch(gymDraftsProvider);
    final tokens = BorrdTheme.of(context);
    // Oldest of the last eight first.
    final bars = [
      for (final s in sessions.take(8).toList().reversed) volumeOf(s.exercises),
    ];
    final highest = bars.fold<double>(0, max);
    return Block(
      title: 'Volume per session',
      trailing: Text('${fmt(sessions.length)} logged'),
      child: sessions.isEmpty
          ? const Empty('No sessions yet.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Semantics(
                  label:
                      'Volume of the last ${bars.length} sessions, oldest '
                      'first: ${bars.map(totalText).join(', ')} kg',
                  child: SizedBox(
                    height: 90,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 6,
                      children: [
                        for (final (i, v) in bars.indexed)
                          Expanded(
                            child: Container(
                              height: highest == 0
                                  ? 3
                                  : max(3, 90 * v / highest),
                              color: i == bars.length - 1
                                  ? tokens.ink
                                  : tokens.line,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Text(
                  'Total weight lifted in your last sessions, from the oldest '
                  'on the left to the latest on the right.',
                  style: body(context, size: 13.6, color: tokens.mute),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, s) in sessions.indexed)
                      // An older one is listed too while it has unsaved input.
                      if (i < _shown ||
                          drafts.containsKey('session:${s.id}')) ...[
                        ListRow(
                          key: ValueKey(s.id),
                          text: workoutName(s.name),
                          sub:
                              '${dateText(sessionDay(s), order)} · '
                              '${totalText(volumeOf(s.exercises))} kg',
                          onTap: () => showSessionDialog(context, s),
                        ),
                        if (drafts.containsKey('session:${s.id}'))
                          DraftNotice(
                            draftKey: 'session:${s.id}',
                            onContinue: () => showSessionDialog(context, s),
                          ),
                      ],
                  ],
                ),
                if (sessions.length > _shown)
                  Btn(
                    'Show older sessions',
                    small: true,
                    onPressed: () => setState(() => _shown += _step),
                  ),
              ],
            ),
    );
  }
}
