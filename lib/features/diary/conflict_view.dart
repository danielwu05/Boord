import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'diary_drafts.dart';
import 'diary_notice.dart';
import 'diary_text.dart';

/// Shown under the editor while an entry has several versions: where the text
/// in the editor comes from, the other texts, and the choice between them.
/// Nothing is lost by waiting or by typing on, and what is not kept stays in
/// the history.
class ConflictView extends ConsumerStatefulWidget {
  const ConflictView({super.key, required this.day, required this.conflict});

  final Day day;
  final FieldConflict conflict;

  @override
  ConsumerState<ConflictView> createState() => _ConflictViewState();
}

class _ConflictViewState extends ConsumerState<ConflictView> {
  bool _failed = false;

  void _settle(String text, String message) {
    final drafts = ref.read(diaryDraftsProvider.notifier);
    final saved = drafts.settle(
      widget.day,
      widget.conflict,
      text,
      message: message,
    );
    if (mounted && _failed == saved) setState(() => _failed = !saved);
  }

  static String _text(FieldVersion version) => switch (version.value) {
    final String text => text,
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    // The text in the editor may have been typed on.
    ref.watch(diaryDraftsProvider.select((drafts) => drafts.of(widget.day)));
    final drafts = ref.read(diaryDraftsProvider.notifier);
    final mine = drafts.textOf(widget.day);
    final base = drafts.baseOf(widget.day);
    final versions = widget.conflict.versions;
    final others = [
      for (final version in versions)
        if (_text(version) != mine && _text(version) != base) version,
    ];
    if (others.isEmpty) return const SizedBox.shrink();
    FieldVersion? own;
    for (final version in versions) {
      if (_text(version) == mine) own = version;
    }
    final today = ref.watch(todayProvider);

    void join() => _settle(
      // By time; what is still being typed is the newest.
      joinTexts([
        for (final version in versions.reversed)
          if (version == own)
            drafts.textOf(widget.day)
          else if (others.contains(version))
            _text(version),
        if (own == null) drafts.textOf(widget.day),
      ]),
      'Joined the texts',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DiaryNotice(
          'This entry was changed on two devices. Keep one text, or join them. '
          'What you do not keep stays in the history.',
          action: Btn(
            'Join the texts',
            small: true,
            icon: Icons.merge,
            onPressed: join,
          ),
        ),
        if (_failed)
          const DiaryNotice(
            'Could not save your choice. Every text is still there. Please try '
            'again.',
          ),
        _Version(
          title: 'The text above',
          origin: own == null ? 'This device, just now' : _origin(own, today),
          onKeep: () =>
              _settle(drafts.textOf(widget.day), 'Kept one of the texts'),
        ),
        for (final version in others)
          _Version(
            title: 'The other text',
            origin: _origin(version, today),
            text: _text(version),
            onKeep: () => _settle(_text(version), 'Kept one of the texts'),
          ),
      ],
    );
  }

  /// Which device wrote [version], and when.
  String _origin(FieldVersion version, Day today) {
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    final id = version.hlc.device;
    // Devices have no names yet. The end of the id tells them apart.
    final device = id == ref.watch(storeProvider).device
        ? 'This device'
        : 'Another device '
              '(${id.length > 4 ? id.substring(id.length - 4) : id})';
    final time = version.hlc.time;
    return '$device, ${entryDate(Day.of(time), order, today)}, '
        '${formatTime(time, time24: time24)}';
  }
}

class _Version extends StatelessWidget {
  const _Version({
    required this.title,
    required this.origin,
    this.text,
    required this.onKeep,
  });

  final String title, origin;
  final String? text;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final text = this.text;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Framed(
        borderColor: tokens.line,
        radius: tokens.r2,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              title,
              style: body(context, size: 14.4, weight: FontWeight.w700),
            ),
            Text(origin, style: body(context, size: 13.6, color: tokens.mute)),
            if (text != null)
              text.trim().isEmpty
                  ? const Empty('The text was removed.')
                  : Text(text),
            Btn('Keep this one', small: true, onPressed: onKeep),
          ],
        ),
      ),
    );
  }
}
