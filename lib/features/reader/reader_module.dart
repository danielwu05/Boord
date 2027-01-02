import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/module.dart';
import 'books.dart';
import 'reader_page.dart';

class ReaderModule extends FeatureModule {
  const ReaderModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'reader',
      title: 'Reader',
      icon: Icons.menu_book_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Add a book', query))
      const SearchHit.action(
        title: 'Add a book',
        pageId: 'reader',
        args: 'add',
      ),
    if (query.isNotEmpty)
      for (final book in ref.watch(booksProvider))
        if (textMatches('${book.title} ${book.author}', query))
          SearchHit(
            kind: 'Books',
            title: bookTitle(book),
            sub: book.author.isEmpty ? null : book.author,
            pageId: 'reader',
            args: book,
          ),
  ];

  static Widget _page(BuildContext context) => const ReaderPage();
}
