import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'diary_drafts.dart';
import 'diary_text.dart';

/// Something about the diary that the user has to know, with what to do.
class DiaryNotice extends StatelessWidget {
  const DiaryNotice(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: Framed(
          color: tokens.accentSoft,
          borderColor: tokens.accent,
          radius: tokens.r2,
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Icon(
                Icons.error_outline,
                size: 20,
                color: tokens.ink,
                applyTextScaling: true,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(text, style: body(context, size: 14.4)),
                    ?action,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says which entries could not be saved, except [shown], which has a message
/// of its own. Shows nothing when all is well.
class UnsavedNotice extends ConsumerWidget {
  const UnsavedNotice({super.key, this.shown});

  /// The day in the editor.
  final Day? shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = [
      for (final day in ref.watch(diaryDraftsProvider).failed)
        if (day != shown) day,
    ];
    if (days.isEmpty) return const SizedBox.shrink();
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final today = ref.watch(todayProvider);
    final names = days.map((day) => entryDate(day, order, today)).join('; ');
    return DiaryNotice(
      'Could not save the diary text for $names. borrd still has it and keeps '
      'trying.',
      action: Btn(
        'Try again',
        small: true,
        onPressed: ref.read(diaryDraftsProvider.notifier).commitAll,
      ),
    );
  }
}
