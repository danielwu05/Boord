import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// Every version of notes that were changed on several devices, to choose one
/// or keep all.
class NoteVersions extends ConsumerWidget {
  const NoteVersions(this.conflict, {super.key, required this.onChosen});

  final FieldConflict conflict;
  final ValueChanged<String> onChosen;

  static String _textOf(FieldVersion version) => switch (version.value) {
    final String text => text,
    _ => '',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        const Text(
          'These notes were changed on several devices. Choose what to keep. '
          'The others stay in the history.',
        ),
        for (final version in conflict.versions)
          Framed(
            borderColor: tokens.line,
            borderWidth: 1.5,
            radius: tokens.r2,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  '${formatShortDay(Day.of(version.hlc.time), order)}, '
                  '${formatTime(version.hlc.time, time24: time24)}',
                  style: body(context, size: 13.6, color: tokens.mute),
                ),
                Text(_textOf(version).isEmpty ? '(Empty)' : _textOf(version)),
                Btn(
                  'Keep this one',
                  small: true,
                  onPressed: () => onChosen(_textOf(version)),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Keep all, one after the other',
            small: true,
            onPressed: () => onChosen(
              conflict.versions
                  .map(_textOf)
                  .where((text) => text.isNotEmpty)
                  .join('\n\n'),
            ),
          ),
        ),
      ],
    );
  }
}
