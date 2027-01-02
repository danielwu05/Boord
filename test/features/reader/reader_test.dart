import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/reader/book_view.dart';
import 'package:borrd/features/reader/books.dart';
import 'package:borrd/features/reader/epub.dart';
import 'package:borrd/features/reader/pdf_view.dart';
import 'package:borrd/features/reader/reader_page.dart';
import 'package:borrd/platform/book_files.dart';
import 'package:borrd/platform/files.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:flutter/material.dart' show SelectableText;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../review/support.dart';
import 'support.dart';

class _FakePages implements PdfPages {
  _FakePages(this.onPlace);

  final ValueChanged<TextPlace> onPlace;
  int cleared = 0;

  @override
  int get count => 5;

  @override
  Future<String> textOf(int page) async => page < 2 ? '' : 'Page $page text.';

  @override
  void go(int page) => onPlace(TextPlace(page));

  @override
  void clearSelection() => cleared++;

  @override
  Future<List<EpubEntry>> contents() async => const [
    EpubEntry('Waves', 3, 0, 0),
  ];
}

void main() {
  late FakeClock clock;
  late Store store;
  late FakeFiles files;
  late FakeBookFiles books;
  late _FakePages pages;
  late ValueChanged<Selected?> select;

  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    files = FakeFiles();
    books = FakeBookFiles();
  });

  Future<ProviderContainer> open(WidgetTester tester, {Size? size}) async {
    await pumpAt(
      tester,
      appPage('reader'),
      size: size ?? desktop,
      store: store,
      clock: clock,
      overrides: [
        filesProvider.overrideWithValue(files),
        bookFilesProvider.overrideWithValue(books),
        pdfViewProvider.overrideWithValue(({
          required path,
          required start,
          required marks,
          required onReady,
          required onPlace,
          required onSelect,
        }) {
          select = onSelect;
          return _FakePdf(() => onReady(pages = _FakePages(onPlace)));
        }),
      ],
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(ReaderPage)),
      listen: false,
    );
  }

  /// For work in another isolate.
  Future<void> wait(WidgetTester tester, Finder until) async {
    for (var i = 0; i < 100 && until.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(until, findsWidgets);
  }

  Future<void> press(WidgetTester tester, String text) async {
    await tester.choose(text);
    await tester.pumpAndSettle();
  }

  final novel = epubOf([
    '<h1>Dawn</h1><p>The lamp was lit. Nobody saw it.</p>',
    '<h1>Dusk</h1><p>The lamp went out.</p>',
  ]);

  Future<ProviderContainer> addNovel(WidgetTester tester, {Size? size}) async {
    files.nextPick = PickedFile('lamp.epub', novel);
    final container = await open(tester, size: size);
    await press(tester, 'Book');
    await wait(tester, find.text('Contents'));
    return container;
  }

  Future<ProviderContainer> addPdf(WidgetTester tester) async {
    files.nextPick = PickedFile(
      'wave_optics.pdf',
      Uint8List.fromList('%PDF-1.7 x'.codeUnits),
    );
    final container = await open(tester);
    await press(tester, 'Book');
    await wait(tester, find.text('Contents'));
    return container;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Close the book'));
    await tester.pumpAndSettle();
  }

  Future<void> selectText(WidgetTester tester, String part) async {
    final paragraph = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .firstWhere((text) => text.controller.text.contains(part));
    final start = paragraph.controller.text.indexOf(part);
    final selection = TextSelection(
      baseOffset: start,
      extentOffset: start + part.length,
    );
    tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .firstWhere(
          (text) => text.textSpan!.toPlainText() == paragraph.controller.text,
        )
        .onSelectionChanged!(selection, null);
    await tester.pumpAndSettle();
  }

  testWidgets('an EPUB is added, read and remembered', (tester) async {
    final container = await addNovel(tester);
    final book = container.read(booksProvider).single;
    expect((book.title, book.author), ('The Lamp', 'Ada Grey'));
    expect(books.files.keys, [bookFile(book)]);
    expect(find.text('Dawn'), findsOneWidget);

    await press(tester, 'Next part');
    expect(find.text('Dusk'), findsOneWidget);
    await close(tester);
    final read = container.read(booksProvider).single;
    expect(read.place, const TextPlace(1));
    expect(read.percent, greaterThan(50));
    expect(read.readAt, testTime.toUtc());

    // Opened and closed again, it stores nothing.
    final commits = store.commitsSince({}).length;
    await press(tester, 'The Lamp');
    await wait(tester, find.text('Dusk'));
    await close(tester);
    expect(store.commitsSince({}).length, commits);
  });

  testWidgets('the same file again is the same book', (tester) async {
    final container = await addNovel(tester);
    await close(tester);
    await press(tester, 'Book');
    await wait(tester, find.text('Contents'));
    await close(tester);
    expect(container.read(booksProvider), hasLength(1));
  });

  testWidgets('a passage can be marked, noted and unmarked', (tester) async {
    final container = await addNovel(tester);
    await selectText(tester, 'lamp was lit');
    await press(tester, 'Note');
    final mark = container.read(highlightsProvider).single;
    expect((mark.text, mark.place), ('lamp was lit', const TextPlace(0, 9)));
    await tester.enterText(find.byType(EditableText).last, 'By whom?');
    await press(tester, 'Save');
    expect(container.read(highlightsProvider).single.note, 'By whom?');

    // Closing it in another way keeps the note too.
    await press(tester, 'Highlights (1)');
    await press(tester, 'lamp was lit');
    await tester.enterText(find.byType(EditableText).last, 'By Ada');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(container.read(highlightsProvider).single.note, 'By Ada');
    await press(tester, 'lamp was lit');
    await press(tester, 'Remove the highlight');
    expect(container.read(highlightsProvider), isEmpty);
  });

  testWidgets('a flashcard starts with the passage', (tester) async {
    await addNovel(tester);
    await selectText(tester, 'Nobody saw it');
    await press(tester, 'Make a flashcard');
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .map((text) => text.controller.text),
      contains('Nobody saw it'),
    );
  });

  testWidgets('the speed reader goes on to the next part', (tester) async {
    await addNovel(tester);
    await press(tester, 'Speed reader');
    expect(find.textContaining('Word 1 of 8'), findsOneWidget);
    await tester.choose('Play');
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('of 5'), findsOneWidget);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Word 5 of 5'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    await press(tester, 'Back to the book');
    expect(find.text('The lamp went out.'), findsOneWidget);
  });

  testWidgets('a PDF: pages, contents, marks over pages, speed', (
    tester,
  ) async {
    final container = await addPdf(tester);
    expect(container.read(booksProvider).single.title, 'wave optics');
    expect(find.text('Page 1 of 5'), findsOneWidget);
    await press(tester, 'Contents');
    await press(tester, 'Waves');
    expect(find.text('Page 4 of 5'), findsOneWidget);

    select([(const TextPlace(3, 8), 'one'), (const TextPlace(4), 'two')]);
    await tester.pumpAndSettle();
    await press(tester, 'Highlight');
    expect(pages.cleared, 1);
    expect(
      [
        for (final mark in container.read(highlightsProvider))
          (mark.place.part, mark.text),
      ],
      [(3, 'one'), (4, 'two')],
    );

    await press(tester, 'Speed reader');
    expect(find.textContaining('Word 1 of 3'), findsOneWidget);
    await press(tester, 'Back to the book');
    await close(tester);
    expect(container.read(booksProvider).single.percent, 75);
  });

  testWidgets('deleting a book takes its marks and its file', (tester) async {
    final container = await addNovel(tester);
    await selectText(tester, 'lamp');
    await press(tester, 'Highlight');
    await close(tester);
    await tester.tap(find.bySemanticsLabel('Delete The Lamp'));
    await tester.pumpAndSettle();
    await press(tester, 'Delete');
    expect(container.read(booksProvider), isEmpty);
    expect(container.read(highlightsProvider), isEmpty);
    expect(books.files, isEmpty);
  });

  testWidgets('a book from another device asks for its file', (tester) async {
    store.commit('From a phone', [
      const Change.set('book', 'other', {'title': 'Far away', 'kind': 'pdf'}),
    ]);
    files.nextPick = PickedFile('lamp.epub', novel);
    await open(tester);
    expect(find.textContaining('not on this device'), findsOneWidget);
    await press(tester, 'Far away');
    await tester.choose('Choose the file');
    await tester.pump();
    await wait(tester, find.textContaining('another file'));
    expect(books.files, isEmpty);
  });

  testWidgets('problems are said', (tester) async {
    await open(tester);
    files.nextPick = PickedFile('a.pdf', Uint8List.fromList([1, 2]));
    await press(tester, 'Book');
    await wait(tester, find.textContaining('neither a PDF nor an EPUB'));
    files.nextPick = PickedFile('lamp.epub', novel);
    books.error = Exception('full');
    await press(tester, 'Book');
    await wait(tester, find.textContaining('could not be stored'));
    expect(store.all('book'), isEmpty);
  });

  testWidgets('an open book fits a small phone with big text', (tester) async {
    final container = await addNovel(tester);
    final book = container.read(booksProvider).single;
    final epub = parseEpub(novel);
    for (final selects in [false, true]) {
      await expectNoOverflowEverywhere(
        tester,
        (_) => ProviderScope(
          overrides: [
            bookFilesProvider.overrideWithValue(books),
            epubProvider(bookFile(book)).overrideWith((ref) => epub),
          ],
          child: BookView(book: book),
        ),
        after: () async {
          await tester.pumpAndSettle();
          if (selects) {
            await selectText(tester, 'lamp');
          } else {
            await press(tester, 'Speed reader');
            await press(tester, 'More settings');
          }
        },
      );
    }
  });
}

class _FakePdf extends StatefulWidget {
  const _FakePdf(this.onReady);

  final VoidCallback onReady;

  @override
  State<_FakePdf> createState() => _FakePdfState();
}

class _FakePdfState extends State<_FakePdf> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady());
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
