import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/try_write.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../cards/card_editor.dart';
import 'books.dart';

String _start(String text) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length <= 60 ? line : '${line.substring(0, 60).trimRight()}…';
}

/// Marks [selected] in [book]. Returns what was stored, or null when that
/// failed.
List<Highlight>? addMarks(WidgetRef ref, Book book, Selected selected) {
  List<Highlight>? stored;
  tryWrite(
    ref.context,
    () => stored = ref
        .read(reposProvider)
        .commit(
          'Marked "${_start(selected.first.$2)}" in "${bookTitle(book)}"',
          (batch) => [
            for (final (place, text) in selected)
              batch.save(
                Highlight(id: '', bookId: book.id, place: place, text: text),
              ),
          ],
        ),
  );
  return stored;
}

/// A mark with its note, which is stored however the dialog closes. [onGo]
/// leads to the mark in the book. With [writes] the note can be typed at once.
Future<void> showMark(
  BuildContext context,
  Highlight mark, {
  VoidCallback? onGo,
  bool writes = false,
}) async {
  final repo = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(highlightRepoProvider);
  final unsaved = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(unsavedProvider);
  var base = mark, note = mark.note;
  void save() {
    final text = note.trim();
    if (text == base.note || repo.get(mark.id) == null) return;
    base = repo.save(
      base.copyWith(note: text),
      base: base,
      message: 'Changed the note on "${_start(mark.text)}"',
    );
  }

  final unwatch = unsaved.watch(() {
    try {
      save();
      return false;
    } catch (_) {
      return true;
    }
  });
  await showBorrdDialog<void>(
    context,
    title: 'Highlight',
    builder: (_) => _Mark(
      mark: mark,
      onGo: onGo,
      writes: writes,
      onNote: (text) => note = text,
    ),
  );
  unwatch();
  if (context.mounted) tryWrite(context, save);
}

class _Mark extends ConsumerWidget {
  const _Mark({
    required this.mark,
    required this.onGo,
    required this.writes,
    required this.onNote,
  });

  final Highlight mark;
  final VoidCallback? onGo;
  final bool writes;
  final ValueChanged<String> onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.accentSoft,
            borderRadius: BorderRadius.circular(tokens.r1),
          ),
          child: Text(mark.text),
        ),
        Field(
          label: 'Note',
          child: TextInput(
            initialValue: mark.note,
            autofocus: writes,
            hint: 'What you think about it',
            maxLines: 5,
            onChanged: onNote,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn('Save', primary: true, onPressed: () => Navigator.pop(context)),
            if (onGo case final go?)
              Btn(
                'Show in the book',
                onPressed: () {
                  Navigator.pop(context);
                  go();
                },
              ),
            Btn(
              'Make a flashcard',
              onPressed: () => showCardEditor(context, front: mark.text),
            ),
            Btn(
              'Remove the highlight',
              onPressed: () {
                final removed = tryWrite(
                  context,
                  () => ref
                      .read(highlightRepoProvider)
                      .delete(
                        mark.id,
                        message: 'Removed the mark on "${_start(mark.text)}"',
                      ),
                );
                if (removed) Navigator.pop(context);
              },
            ),
          ],
        ),
      ],
    );
  }
}
