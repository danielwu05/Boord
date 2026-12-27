import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../ui/ui.dart';
import 'diary_drafts.dart';
import 'diary_editor.dart';
import 'diary_notice.dart';
import 'diary_text.dart';
import 'mood_row.dart';
import 'quick_note.dart';

/// The day that is open during a visit. Locking the diary removes its page, and
/// unlocking comes back to the same visit.
class _Place {
  Visit? visit;
  late Day day;
}

final _placeProvider = Provider<_Place>((ref) => _Place());

/// Opens on the day in its arguments, or on today. It stays on that day past
/// midnight, so that a late text is not split.
class DiaryPage extends ConsumerStatefulWidget {
  const DiaryPage({super.key});

  @override
  ConsumerState<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends ConsumerState<DiaryPage> {
  final _editor = GlobalKey();
  late final _Place _place;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // A note that a crash or a lock left behind. Not at once, since providers
    // must not change while widgets are built.
    scheduleMicrotask(ref.read(quickNoteProvider.notifier).addIfLeft);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _place = ref.read(_placeProvider);
    final visit = context
        .dependOnInheritedWidgetOfExactType<VisitScope>()
        ?.visit;
    if (visit == null || !identical(_place.visit, visit)) {
      _place
        ..visit = visit
        ..day = argsOf<Day>(context) ?? ref.read(todayProvider);
    }
  }

  void _open(Day day) {
    setState(() => _place.day = day);
    // On narrow windows the list is far below the editor.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final editor = _editor.currentContext;
      if (editor != null && ScreenSize.of(editor).isNarrow) {
        Scrollable.ensureVisible(editor);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final day = _place.day;
    final count = ref.watch(diaryListProvider.select((list) => list.length));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Diary',
          actions: [Text('${full(count)} ${count == 1 ? 'entry' : 'entries'}')],
        ),
        UnsavedNotice(shown: day),
        TwoCol(
          firstOnTopWhenNarrow: false,
          first: _Entries(shown: day, onOpen: _open),
          second: KeyedSubtree(
            key: _editor,
            child: DiaryEditor(key: ValueKey(day), day: day, onOpen: _open),
          ),
        ),
      ],
    );
  }
}

class _Entries extends ConsumerStatefulWidget {
  const _Entries({required this.shown, required this.onOpen});

  final Day shown;
  final ValueChanged<Day> onOpen;

  @override
  ConsumerState<_Entries> createState() => _EntriesState();
}

class _EntriesState extends ConsumerState<_Entries> {
  int _limit = 12;

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(diaryListProvider);
    final (previews, order) = ref.watch(
      settingsProvider.select((s) => (s.diaryPreviews, s.dateFormat)),
    );
    final today = ref.watch(todayProvider);
    final conflicts = ref.watch(diaryVersionsProvider);
    final hidden = entries.length - _limit;
    return Block(
      title: 'Entries',
      child: entries.isEmpty
          ? const Empty('No entries yet. Write about your day to start.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries.take(_limit))
                  ListRow(
                    text: entryDate(entry.day, order, today),
                    sub: [
                      if (entry.day == widget.shown) 'Open now',
                      if (conflicts.containsKey(entry.id)) 'Two versions',
                      if (entry.text.trim().isEmpty) ...[
                        if (entry.mood != null) 'Only a mood',
                      ] else if (previews)
                        previewOf(entry.text)
                      else
                        wordsText(entry.text),
                    ].join(' · '),
                    trailing: switch (entry.mood) {
                      final mood? => MoodIcon(mood),
                      null => null,
                    },
                    onTap: () => widget.onOpen(entry.day),
                  ),
                if (hidden > 0) ...[
                  MoreLine(hidden),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Btn(
                      'Show ${min(hidden, 50)} more',
                      small: true,
                      onPressed: () => setState(() => _limit += 50),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
