import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' show Icons, MaterialPageRoute;
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../platform/book_files.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../cards/card_editor.dart';
import 'books.dart';
import 'epub.dart';
import 'epub_view.dart';
import 'marks.dart';
import 'pdf_view.dart';
import 'speed_reader.dart';

/// Opens [book] over the whole app, at [at] or where the user stopped.
Future<void> openBook(BuildContext context, Book book, {TextPlace? at}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => BookView(book: book, start: at),
      ),
    );

final _scaleProvider = NotifierProvider<_Scale, int>(_Scale.new);

/// The size of the text of books on this device, in percent.
class _Scale extends Notifier<int> {
  static const _key = 'book text';

  @override
  int build() {
    final stored = ref.watch(storeProvider).deviceValue(_key);
    return (int.tryParse(stored ?? '') ?? 100).clamp(70, 200);
  }

  void set(int percent) {
    state = percent.clamp(70, 200);
    try {
      ref.read(storeProvider).setDeviceValue(_key, jsonEncode(state));
    } catch (_) {
      // It lasts until the app closes.
    }
  }
}

class BookView extends ConsumerStatefulWidget {
  const BookView({super.key, required this.book, this.start});

  final Book book;
  final TextPlace? start;

  @override
  ConsumerState<BookView> createState() => _BookViewState();
}

class _BookViewState extends ConsumerState<BookView> {
  late final Repo<Book> _repo;
  late final Clock _clock;
  late final VoidCallback _unwatch;
  late final AppLifecycleListener _lifecycle;

  /// Where the view of the text starts, with a key that changes to make it
  /// start anew.
  late TextPlace _from = widget.start ?? widget.book.place;
  GlobalKey<EpubViewState> _epubView = GlobalKey();

  /// The place on screen now.
  late TextPlace _place = _from;
  late TextPlace _stored = widget.book.place;

  Epub? _epub;
  PdfPages? _pages;
  Selected? _selected;
  bool _isFast = false;

  bool get _isPdf => widget.book.kind == BookKind.pdf;

  /// Null until the book is open.
  int? get _parts => _isPdf ? _pages?.count : _epub?.parts.length;

  @override
  void initState() {
    super.initState();
    // Needed after the page is gone.
    _repo = ref.read(bookRepoProvider);
    _clock = ref.read(clockProvider);
    _unwatch = ref.read(unsavedProvider).watch(() {
      _keepPlace();
      return false; // A lost place is no reason to stay open.
    });
    _lifecycle = AppLifecycleListener(onHide: _keepPlace);
  }

  @override
  void dispose() {
    _unwatch();
    _lifecycle.dispose();
    _keepPlace();
    super.dispose();
  }

  int get _percent {
    final parts = _parts;
    if (parts == null || parts == 0) return widget.book.percent;
    final share = _isPdf
        ? (parts == 1 ? 1 : _place.part / (parts - 1))
        : _epub!.share(_place.part, _place.at);
    return (share * 100).round().clamp(0, 100);
  }

  /// Stores where the user is, once for a visit and not for each step.
  void _keepPlace() {
    if (_parts == null || _place == _stored) return;
    final book = _repo.get(widget.book.id);
    if (book == null) return;
    try {
      _repo.save(
        book.copyWith(place: _place, percent: _percent, readAt: _clock.now()),
        base: book,
        message: 'Read "${bookTitle(book)}" up to $_percent%',
      );
      _stored = _place;
    } catch (_) {
      // Tried again the next time.
    }
  }

  void _go(TextPlace place) {
    setState(() {
      _from = _place = place;
      _epubView = GlobalKey();
      _selected = null;
      _isFast = false;
    });
    _pages?.go(place.part);
  }

  void _onPlace(TextPlace place) {
    if (place == _place) return;
    setState(() => _place = place);
  }

  void _clearSelection() {
    _pages?.clearSelection();
    _epubView.currentState?.clearSelection();
    setState(() => _selected = null);
  }

  List<Highlight>? _mark() {
    final marks = addMarks(ref, widget.book, _selected!);
    if (marks != null) _clearSelection();
    return marks;
  }

  Future<void> _contents() async {
    final entries = _isPdf ? await _pages!.contents() : _epub!.contents;
    if (!mounted) return;
    final place = await showBorrdDialog<TextPlace>(
      context,
      title: 'Contents',
      builder: (context) => entries.isEmpty
          ? const Empty('This book has no table of contents.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries)
                  Padding(
                    padding: EdgeInsets.only(
                      left: 14.0 * entry.depth.clamp(0, 4),
                    ),
                    child: ListRow(
                      text: entry.title,
                      trailing: _isPdf ? Text('${entry.part + 1}') : null,
                      onTap: () => Navigator.pop(
                        context,
                        TextPlace(entry.part, entry.at),
                      ),
                    ),
                  ),
              ],
            ),
    );
    if (place != null && mounted) _go(place);
  }

  void _marks() => unawaited(
    showBorrdDialog<void>(
      context,
      title: 'Highlights and notes',
      builder: (_) => _Marks(
        book: widget.book,
        nameOf: _nameOf,
        onGo: (mark) => _go(mark.place),
      ),
    ),
  );

  String _nameOf(int part) =>
      _isPdf ? 'Page ${part + 1}' : _epub?.nameOf(part) ?? '';

  Widget _view(List<Highlight> marks) {
    final name = bookFile(widget.book);
    if (_isPdf) {
      return _File(
        name: name,
        builder: (path) => ref.read(pdfViewProvider)(
          path: path,
          start: _from,
          marks: marks,
          onReady: (pages) => setState(() => _pages = pages),
          onPlace: _onPlace,
          onSelect: (selected) => setState(() => _selected = selected),
        ),
      );
    }
    return switch (ref.watch(epubProvider(name))) {
      AsyncData(:final value) => EpubView(
        key: _epubView,
        epub: _epub = value,
        file: name,
        start: _from,
        scale: ref.watch(_scaleProvider) / 100,
        marks: marks,
        onPlace: _onPlace,
        onSelect: (selected) => setState(() => _selected = selected),
        onMark: (mark) => unawaited(showMark(context, mark)),
        onGo: _go,
      ),
      AsyncError(:final error) => _Message(
        error is BookException
            ? error.message
            : 'The file of this book could not be read.',
      ),
      _ => const _Message('Opening the book…'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    ref.listen(epubProvider(bookFile(widget.book)), (_, next) {
      // The bars around the text need it too.
      if (next.hasValue && _epub == null) {
        setState(() => _epub = next.requireValue);
      }
    });
    final marks = [
      for (final mark in ref.watch(highlightsProvider))
        if (mark.bookId == widget.book.id) mark,
    ];
    final view = _view(marks);
    final parts = _parts;
    final selected = _selected;
    final scale = ref.watch(_scaleProvider);
    final text = selected?.map((s) => s.$2).join('\n');
    return ColoredBox(
      color: tokens.background,
      child: DefaultTextStyle(
        style: body(context),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Bar(
                bottom: false,
                child: Row(
                  spacing: 10,
                  children: [
                    IconBtn(
                      Icons.arrow_back,
                      label: 'Close the book',
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              bookTitle(widget.book),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: display(
                                context,
                                size: 16.8,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (parts != null)
                            Text(
                              _isPdf
                                  ? 'Page ${_place.part + 1} of $parts'
                                  : '${_nameOf(_place.part)} · $_percent%',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: body(
                                context,
                                size: 13.6,
                                color: tokens.mute,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    // Kept, so that a PDF stays open behind the speed reader.
                    Positioned.fill(
                      child: Offstage(
                        offstage: _isFast,
                        child: TickerMode(enabled: !_isFast, child: view),
                      ),
                    ),
                    if (_isFast)
                      Positioned.fill(
                        child: SpeedReader(
                          start: _place,
                          parts: parts!,
                          textOf: _isPdf
                              ? _pages!.textOf
                              : (part) async => _epub!.parts[part].text,
                          onPlace: _onPlace,
                          onDone: () => _go(_place),
                        ),
                      ),
                  ],
                ),
              ),
              if (parts != null && !_isFast)
                _Bar(
                  bottom: true,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: text == null
                        ? [
                            Btn('Contents', small: true, onPressed: _contents),
                            Btn(
                              marks.isEmpty
                                  ? 'Highlights'
                                  : 'Highlights (${marks.length})',
                              small: true,
                              onPressed: _marks,
                            ),
                            Btn(
                              'Speed reader',
                              small: true,
                              onPressed: () => setState(() => _isFast = true),
                            ),
                            if (!_isPdf) ...[
                              IconBtn(
                                Icons.text_decrease,
                                small: true,
                                label: 'Smaller text',
                                onPressed: scale <= 70
                                    ? null
                                    : () => _resize(scale - 10),
                              ),
                              IconBtn(
                                Icons.text_increase,
                                small: true,
                                label: 'Bigger text',
                                onPressed: scale >= 200
                                    ? null
                                    : () => _resize(scale + 10),
                              ),
                            ],
                          ]
                        : [
                            Btn(
                              'Highlight',
                              primary: true,
                              small: true,
                              onPressed: _mark,
                            ),
                            Btn(
                              'Note',
                              small: true,
                              onPressed: () {
                                final mark = _mark()?.first;
                                if (mark != null) {
                                  unawaited(
                                    showMark(context, mark, writes: true),
                                  );
                                }
                              },
                            ),
                            Btn(
                              'Make a flashcard',
                              small: true,
                              onPressed: () => unawaited(
                                showCardEditor(context, front: text),
                              ),
                            ),
                            Btn(
                              'Copy',
                              small: true,
                              onPressed: () {
                                unawaited(
                                  Clipboard.setData(ClipboardData(text: text)),
                                );
                                _clearSelection();
                              },
                            ),
                          ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _resize(int percent) {
    ref.read(_scaleProvider.notifier).set(percent);
    // Otherwise the text on screen would move away.
    _go(_place);
  }
}

/// The path of a book's file, or why there is none.
class _File extends ConsumerStatefulWidget {
  const _File({required this.name, required this.builder});

  final String name;
  final Widget Function(String path) builder;

  @override
  ConsumerState<_File> createState() => _FileState();
}

class _FileState extends ConsumerState<_File> {
  late final _path = ref.read(bookFilesProvider).path(widget.name);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _path,
    builder: (context, path) => path.hasData
        ? widget.builder(path.requireData)
        : const _Message('Opening the book…'),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(20), child: Empty(text)),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.bottom, required this.child});

  final bool bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final line = BorderSide(color: tokens.line);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.card,
        border: bottom ? Border(top: line) : Border(bottom: line),
      ),
      child: child,
    );
  }
}

class _Marks extends ConsumerWidget {
  const _Marks({required this.book, required this.nameOf, required this.onGo});

  final Book book;
  final String Function(int part) nameOf;
  final ValueChanged<Highlight> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marks = [
      for (final mark in ref.watch(highlightsProvider))
        if (mark.bookId == book.id) mark,
    ];
    if (marks.isEmpty) {
      return const Empty(
        'Nothing yet. Select a passage, then press Highlight or Note.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final mark in marks)
          ListRow(
            key: ValueKey(mark.id),
            text: mark.text,
            sub: [
              nameOf(mark.place.part),
              if (mark.note.isNotEmpty) mark.note,
            ].join(' · '),
            onTap: () => unawaited(
              showMark(
                context,
                mark,
                onGo: () {
                  // Closes this list too.
                  Navigator.pop(context);
                  onGo(mark);
                },
              ),
            ),
          ),
      ],
    );
  }
}
