import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import 'diary_drafts.dart';
import 'search_text.dart';

/// An entry with its texts made ready for [SearchText.matches]: the one it shows,
/// and the others when it has several versions.
typedef SearchableEntry = ({DiaryEntry entry, List<SearchText> texts});

/// Every listed entry, newest first. Preparing the texts of a long diary takes
/// a while, so they are kept from one letter to the next. They are dropped when
/// search closes.
final searchableDiaryProvider = Provider.autoDispose<List<SearchableEntry>>((
  ref,
) {
  final versions = ref.watch(diaryVersionsProvider);
  return [
    for (final entry in ref.watch(diaryListProvider))
      (
        entry: entry,
        texts: [
          for (final text in {entry.text, ...?versions[entry.id]})
            SearchText(text),
        ],
      ),
  ];
});
