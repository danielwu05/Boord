import 'dart:async';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/confirm.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/problem.dart';
import '../../ui/ui.dart';
import 'book_view.dart';
import 'books.dart';
import 'epub.dart' show BookException;

enum _Show { all, pdf, epub, reading }

/// The library. Opened with a [Book] it opens that one, and with the word
/// `add` it asks for a file.
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({super.key});

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> {
  _Show _show = _Show.all;
  bool _busy = false, _started = false;
  String? _problem;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final book = argsOf<Book>(context);
    final adds = argsOf<String>(context) == 'add';
    if (book == null && !adds) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(adds ? _add() : _open(book!));
    });
  }

  Future<void> _add([Book? expected]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      final book = await addBook(ref, expected: expected);
      if (book != null && mounted) unawaited(openBook(context, book));
    } on BookException catch (error) {
      problem = error.message;
    } catch (error) {
      problem = 'The book could not be added. $error';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<void> _open(Book book) async {
    final Set<String> names;
    try {
      names = await ref.read(bookNamesProvider.future);
    } catch (_) {
      if (mounted) setState(() => _problem = 'The books could not be read.');
      return;
    }
    if (!mounted) return;
    if (names.contains(bookFile(book))) return openBook(context, book);
    final add = await confirm(
      context,
      title: bookTitle(book),
      text:
          'The file of this book is not on this device. Books are not synced, '
          'only your place, highlights and notes. Add the same file here to '
          'go on reading.',
      action: 'Choose the file',
    );
    if (add && mounted) await _add(book);
  }

  Future<void> _delete(Book book) async {
    final sure = await confirm(
      context,
      title: 'Delete "${bookTitle(book)}"?',
      text:
          'Its highlights and notes go too, on all your devices. The file you '
          'added it from stays where it is.',
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    try {
      await deleteBook(ref, book);
    } catch (error) {
      if (mounted) setState(() => _problem = 'Nothing was deleted. $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final books = ref.watch(booksProvider);
    final names = ref.watch(bookNamesProvider).value;
    final marks = <String, int>{};
    for (final mark in ref.watch(highlightsProvider)) {
      marks.update(mark.bookId, (n) => n + 1, ifAbsent: () => 1);
    }
    final shown = [
      for (final book in books)
        if (switch (_show) {
          _Show.all => true,
          _Show.pdf => book.kind == BookKind.pdf,
          _Show.epub => book.kind == BookKind.epub,
          _Show.reading => book.readAt != null && book.percent < 100,
        })
          book,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Reader',
          sub: 'PDF and EPUB books, with your highlights and notes',
          actions: [
            Btn(
              _busy ? 'Adding…' : 'Book',
              icon: Icons.add,
              primary: true,
              onPressed: _busy ? null : _add,
            ),
          ],
        ),
        if (_problem case final problem?) Problem(problem),
        Block(
          title: 'Library',
          trailing: Text(
            books.length == 1 ? '1 book' : '${books.length} books',
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              if (books.isEmpty)
                const Empty(
                  'Your library is empty. Add a PDF or an EPUB from this '
                  'device.',
                )
              else ...[
                Seg(
                  options: const [
                    (_Show.all, 'All'),
                    (_Show.pdf, 'PDF'),
                    (_Show.epub, 'EPUB'),
                    (_Show.reading, 'Reading'),
                  ],
                  value: _show,
                  onChanged: (show) => setState(() => _show = show),
                ),
                if (shown.isEmpty) const Empty('No books here.'),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final book in shown)
                      ListRow(
                        key: ValueKey(book.id),
                        text: bookTitle(book),
                        sub: [
                          if (book.author.isNotEmpty) book.author,
                          if (marks[book.id] case final n?)
                            n == 1 ? '1 highlight' : '$n highlights',
                          if (names != null && !names.contains(bookFile(book)))
                            'not on this device',
                        ].join(' · '),
                        onTap: () => unawaited(_open(book)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            ChipLabel(book.kind.name.toUpperCase()),
                            ProgressBar(
                              book.percent / 100,
                              width: 50,
                              label: 'Read so far',
                            ),
                            IconBtn(
                              Icons.delete_outline,
                              small: true,
                              label: 'Delete ${bookTitle(book)}',
                              onPressed: () => unawaited(_delete(book)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
