import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/module.dart';
import 'diary_drafts.dart';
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
    for (final entry in ref.watch(diaryListProvider)) {
      final title = 'Entry · ${entryDate(entry.day, order, today)}';
      if (!textMatches(title, query) && !textMatches(entry.text, query)) {
        continue;
      }
      hits.add(
        SearchHit(
          kind: 'Diary',
          title: title,
          sub: previews && entry.text.trim().isNotEmpty
              ? previewOf(entry.text)
              : null,
          pageId: 'diary',
          args: entry.day,
          private: true,
        ),
      );
    }
    return hits;
  }
}
