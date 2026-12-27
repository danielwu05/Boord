import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'diary_drafts.dart';
import 'diary_notice.dart';
import 'diary_text.dart';

const _faces = [
  Icons.sentiment_very_dissatisfied_outlined,
  Icons.sentiment_dissatisfied_outlined,
  Icons.sentiment_neutral_outlined,
  Icons.sentiment_satisfied_outlined,
  Icons.sentiment_very_satisfied_outlined,
];

/// The face of a [mood] from 1 to 5.
class MoodIcon extends StatelessWidget {
  const MoodIcon(this.mood, {super.key});

  final int mood;

  @override
  Widget build(BuildContext context) => Icon(
    _faces[mood - 1],
    size: 20,
    color: BorrdTheme.of(context).mute,
    semanticLabel: 'Mood: ${moodNames[mood - 1].toLowerCase()}',
    applyTextScaling: true,
  );
}

/// The five moods of a day. A tap saves at once, and a tap on the chosen one
/// clears it.
class MoodRow extends ConsumerStatefulWidget {
  const MoodRow({super.key, required this.day});

  final Day day;

  @override
  ConsumerState<MoodRow> createState() => _MoodRowState();
}

class _MoodRowState extends ConsumerState<MoodRow> {
  static const _wait = Duration(milliseconds: 300);

  bool _failed = false;

  /// The mood that was just pressed. The second tap of a double tap on it would
  /// take the first one back.
  int? _pressed;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _press(int value, int? mood) {
    if (value == _pressed) return;
    _pressed = value;
    _timer?.cancel();
    _timer = Timer(_wait, () => _pressed = null);
    _set(value == mood ? null : value);
  }

  void _set(int? mood) {
    final drafts = ref.read(diaryDraftsProvider.notifier);
    final saved = drafts.setMood(widget.day, mood);
    if (_failed == saved) setState(() => _failed = !saved);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final id = DiaryEntry.idFor(widget.day);
    final mood = ref.watch(
      diaryEntriesProvider.select((entries) => entries.byId(id)?.mood),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var value = 1; value <= 5; value++)
              Pressable(
                onTap: () => _press(value, mood),
                label: 'Mood: ${moodNames[value - 1].toLowerCase()}',
                selected: value == mood,
                minSize: 44,
                radius: 22,
                builder: (context, active) => Framed(
                  color: value == mood
                      ? tokens.accentSoft
                      : (active ? tokens.fill2 : null),
                  borderColor: value == mood ? tokens.accent : tokens.line,
                  borderWidth: 2,
                  radius: 22,
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    _faces[value - 1],
                    size: 24,
                    color: value == mood ? tokens.ink : tokens.mute,
                  ),
                ),
              ),
            if (mood != null)
              ExcludeSemantics(
                child: Text(
                  moodNames[mood - 1],
                  style: body(context, size: 14.4, color: tokens.mute),
                ),
              ),
          ],
        ),
        if (_failed)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: DiaryNotice('Could not save the mood. Please try again.'),
          ),
      ],
    );
  }
}
