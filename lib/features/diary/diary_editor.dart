import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'conflict_view.dart';
import 'diary_drafts.dart';
import 'diary_notice.dart';
import 'diary_text.dart';
import 'linked_items.dart';
import 'mood_row.dart';

/// The entry of one day. Give it a key with the day, so that another day gets
/// an editor of its own.
class DiaryEditor extends ConsumerStatefulWidget {
  const DiaryEditor({super.key, required this.day, required this.onOpen});

  final Day day;

  /// Shows another day.
  final ValueChanged<Day> onOpen;

  @override
  ConsumerState<DiaryEditor> createState() => _DiaryEditorState();
}

class _DiaryEditorState extends ConsumerState<DiaryEditor> {
  late final DiaryDrafts _drafts;
  late final TextEditingController _text;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _drafts = ref.read(diaryDraftsProvider.notifier);
    _text = TextEditingController(text: _drafts.open(widget.day));
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _drafts.close(widget.day);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Leaving the text puts it in the history, so that a dialog over the page
  /// finds it there. Switching to another window does not: a commit each time
  /// would fill the history.
  void _onFocus() {
    final app = WidgetsBinding.instance.lifecycleState;
    if (!_focus.hasFocus && (app == null || app == AppLifecycleState.resumed)) {
      _drafts.commit(widget.day);
    }
  }

  /// Shows a text that was not typed here. The cursor stays where it can.
  void _adopt() {
    final text = _drafts.textOf(widget.day);
    final old = _text.value;
    if (old.text == text) return;
    int fit(int offset) => offset.clamp(-1, text.length);
    _text.value = TextEditingValue(
      text: text,
      selection: old.selection.copyWith(
        baseOffset: fit(old.selection.baseOffset),
        extentOffset: fit(old.selection.extentOffset),
      ),
      composing: text.startsWith(old.text) ? old.composing : TextRange.empty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    ref.listen(
      diaryDraftsProvider.select((drafts) => drafts.of(day).edition),
      (_, _) => _adopt(),
    );
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final id = DiaryEntry.idFor(day);
    final conflicts = [
      for (final conflict in ref.watch(conflictsProvider))
        if (conflict.type == DiaryEntry.typeName && conflict.id == id) conflict,
    ];
    return Block(
      title: entryTitle(day, order, today),
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (day != today)
            Btn('Today', small: true, onPressed: () => widget.onOpen(today)),
          IconBtn(
            Icons.chevron_left,
            label: 'Day before',
            small: true,
            onPressed: () => widget.onOpen(day.addDays(-1)),
          ),
          IconBtn(
            Icons.chevron_right,
            label: 'Day after',
            small: true,
            onPressed: day.compareTo(today) < 0
                ? () => widget.onOpen(day.addDays(1))
                : null,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Field(
            label: 'Mood',
            child: MoodRow(day: day),
          ),
          Field(
            label: 'Entry',
            child: TextInput(
              controller: _text,
              focusNode: _focus,
              maxLines: 8,
              hint: 'How was your day?',
              keyboardType: TextInputType.multiline,
              onChanged: (text) => _drafts.type(day, text),
            ),
          ),
          _SaveLine(day: day),
          for (final conflict in conflicts)
            ConflictView(day: day, conflict: conflict),
          Field(
            label: day == today ? 'Linked today' : 'Linked on this day',
            child: LinkedItems(day: day),
          ),
        ],
      ),
    );
  }
}

/// Whether the text is safe.
class _SaveLine extends ConsumerWidget {
  const _SaveLine({required this.day});

  final Day day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      diaryDraftsProvider.select((drafts) => drafts.of(day).status),
    );
    final drafts = ref.read(diaryDraftsProvider.notifier);
    if (status == DraftStatus.failed) {
      return DiaryNotice(
        'Could not save this text. It is still here, and borrd keeps trying.',
        action: Btn(
          'Try again',
          small: true,
          onPressed: () => drafts.commit(day),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        status == DraftStatus.waiting ? 'Saving' : 'Saved while you write',
        style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
      ),
    );
  }
}
