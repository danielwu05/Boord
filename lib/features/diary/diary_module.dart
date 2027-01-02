import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import 'diary_search.dart';
import 'diary_page.dart';
import 'diary_text.dart';
import 'diary_today.dart';

class DiaryModule extends FeatureModule {
  const DiaryModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'diary',
      title: 'Diary',
      icon: Icons.menu_book_outlined,
      group: NavGroup.life,
      private: true,
      builder: _build,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'diary', title: 'Diary', private: true, builder: _diary),
    BlockDef(key: 'note', title: 'Quick note', private: true, builder: _note),
  ];

  @override
  List<Notice> notices(Ref ref, Day day) => [
    if (!ref
        .watch(diaryEntriesProvider)
        .any((entry) => entry.day == day && entry.text.trim().isNotEmpty))
      Notice(
        id: 'diary $day',
        kind: NoticeKind.diary,
        title: 'Diary',
        text: "Time for today's entry",
        at: day.at(21),
        until: day.addDays(1).at(0),
        pageId: 'diary',
        args: day,
        private: true,
      ),
  ];

  static Widget _build(BuildContext context) => const DiaryPage();
  static Widget _diary(BuildContext context) => const DiaryBlock();
  static Widget _note(BuildContext context) => const NoteBlock();

  @override
  List<SearchHit> search(Ref ref, String query) {
    final today = ref.watch(todayProvider);
    const write = "Write today's diary entry";
    final hits = [
      if (textMatches(write, query))
        SearchHit.action(
          title: write,
          pageId: 'diary',
          args: today,
          private: true,
        ),
    ];
    if (query.isEmpty) return hits;
    final (previews, order) = ref.watch(
      settingsProvider.select((s) => (s.diaryPreviews, s.dateFormat)),
    );
    for (final (:entry, :texts) in ref.watch(searchableDiaryProvider)) {
      final title = 'Entry · ${entryDate(entry.day, order, today)}';
      // The text that was found, which may be a version that is not on top.
      final found = texts.where((text) => text.matches(query)).firstOrNull;
      if (found == null && !textMatches(title, query)) continue;
      final text = found?.text ?? entry.text;
      hits.add(
        SearchHit(
          kind: 'Diary',
          title: title,
          sub: previews && text.trim().isNotEmpty ? previewOf(text) : null,
          pageId: 'diary',
          args: entry.day,
          private: true,
        ),
      );
    }
    return hits;
  }
}
