import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'diary_drafts.dart';
import 'diary_notice.dart';
import 'diary_text.dart';
import 'mood_row.dart';
import 'quick_note.dart';

/// Today's mood and the way to today's entry.
class DiaryBlock extends ConsumerWidget {
  const DiaryBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(diaryListProvider);
    final today = ref.watch(todayProvider);
    final (previews, order) = ref.watch(
      settingsProvider.select((s) => (s.diaryPreviews, s.dateFormat)),
    );
    final text = entries.byId(DiaryEntry.idFor(today))?.text.trim() ?? '';
    final conflict = ref.watch(diaryVersionsProvider).keys.firstOrNull;
    final twoVersions = entries.byId(conflict)?.day;
    return Block(
      title: 'Diary',
      trailing: Text(
        '${fmt(entries.length)} ${entries.length == 1 ? 'entry' : 'entries'}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const UnsavedNotice(),
          if (twoVersions != null)
            DiaryNotice(
              'The entry of ${entryDate(twoVersions, order, today)} has two '
              'versions.',
              action: Btn(
                'Choose',
                small: true,
                onPressed: () => goTo(context, 'diary', args: twoVersions),
              ),
            ),
          MoodRow(day: today),
          const SizedBox(height: 10),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                previews ? previewOf(text, length: 160) : wordsText(text),
                style: body(
                  context,
                  color: previews ? null : BorrdTheme.of(context).mute,
                ),
              ),
            ),
          Btn(
            text.isEmpty ? "Write today's entry" : "Open today's entry",
            small: true,
            onPressed: () => goTo(context, 'diary', args: today),
          ),
        ],
      ),
    );
  }
}

/// A few words for today's entry, without leaving Today.
class NoteBlock extends ConsumerStatefulWidget {
  const NoteBlock({super.key});

  @override
  ConsumerState<NoteBlock> createState() => _NoteBlockState();
}

class _NoteBlockState extends ConsumerState<NoteBlock> {
  late final QuickNote _note;
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _note = ref.read(quickNoteProvider.notifier)..attach();
    _text = TextEditingController(text: _note.text);
  }

  @override
  void dispose() {
    _note.detach();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(quickNoteProvider);
    ref.listen(quickNoteProvider.select((note) => note.edition), (_, _) {
      if (_text.text != _note.text) _text.text = _note.text;
    });
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final day = view.day ?? today;
    final entry = day == today
        ? "today's diary entry"
        : 'the diary entry of ${entryDate(day, order, today)}';
    return Block(
      title: 'Quick note',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          TextInput(
            controller: _text,
            maxLines: 3,
            hint: 'Something to remember',
            keyboardType: TextInputType.multiline,
            onChanged: _note.type,
          ),
          if (view.status == DraftStatus.failed)
            const DiaryNotice(
              'Could not save this note. It is still here. Please try again.',
            ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ValueListenableBuilder(
                valueListenable: _text,
                builder: (_, value, _) => Btn(
                  'Add',
                  small: true,
                  onPressed: value.text.trim().isEmpty ? null : _note.add,
                ),
              ),
              Semantics(
                liveRegion: view.added,
                child: Text(
                  view.added ? 'Saved to $entry' : 'Goes to $entry',
                  style: body(
                    context,
                    size: 13.6,
                    color: BorrdTheme.of(context).mute,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
