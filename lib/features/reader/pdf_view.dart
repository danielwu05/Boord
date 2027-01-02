import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../data/models.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'books.dart';
import 'epub.dart' show EpubEntry;

/// The pages of a PDF that is open, for what is around them.
abstract class PdfPages {
  int get count;
  Future<String> textOf(int page);
  void go(int page);
  void clearSelection();
  Future<List<EpubEntry>> contents();
}

typedef PdfViewBuilder = Widget Function({
  required String path,
  required TextPlace start,
  required List<Highlight> marks,
  required ValueChanged<PdfPages> onReady,
  required ValueChanged<TextPlace> onPlace,
  required ValueChanged<Selected?> onSelect,
});

/// What shows a PDF. Tests have no PDFium, so they use something else.
final pdfViewProvider = Provider<PdfViewBuilder>((ref) => PdfView.new);

class _OpenPdf implements PdfPages {
  _OpenPdf(this._document, this._controller);

  final PdfDocument _document;
  final PdfViewerController _controller;

  @override
  int get count => _document.pages.length;

  @override
  Future<String> textOf(int page) async =>
      (await _document.pages[page].loadStructuredText()).fullText;

  @override
  void go(int page) => unawaited(_controller.goToPage(pageNumber: page + 1));

  @override
  void clearSelection() =>
      unawaited(_controller.textSelectionDelegate.clearTextSelection());

  @override
  Future<List<EpubEntry>> contents() async {
    final found = <EpubEntry>[];
    void add(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        if (node.dest case final dest?) {
          found.add(EpubEntry(node.title, dest.pageNumber - 1, 0, depth));
        }
        if (depth < 8) add(node.children, depth + 1);
      }
    }

    add(await _document.loadOutline(), 0);
    return found;
  }
}

/// A PDF in the file at [path].
class PdfView extends StatefulWidget {
  const PdfView({
    super.key,
    required this.path,
    required this.start,
    required this.marks,
    required this.onReady,
    required this.onPlace,
    required this.onSelect,
  });

  final String path;
  final TextPlace start;
  final List<Highlight> marks;
  final ValueChanged<PdfPages> onReady;
  final ValueChanged<TextPlace> onPlace;
  final ValueChanged<Selected?> onSelect;

  @override
  State<PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<PdfView> {
  final _controller = PdfViewerController();

  /// As wide as the window, but not so wide that lines are hard to follow.
  static double _firstZoom(
    PdfDocument document,
    PdfViewerController _,
    double _,
    double cover,
  ) => min(cover, 900 / document.pages.first.width);

  /// The text of the pages with marks, once it is known.
  final _texts = <int, PdfPageText?>{};
  int _round = 0;

  @override
  void didUpdateWidget(PdfView old) {
    super.didUpdateWidget(old);
    if (old.marks != widget.marks && _controller.isReady) {
      _controller.invalidate();
    }
  }

  Future<void> _onSelect(PdfTextSelection selection) async {
    final round = ++_round;
    if (!selection.hasSelectedText) return widget.onSelect(null);
    final ranges = await selection.getSelectedTextRanges();
    if (!mounted || round != _round) return;
    final selected = [
      for (final range in ranges)
        if (range.text.trim().isNotEmpty)
          (TextPlace(range.pageNumber - 1, range.start), range.text),
    ];
    widget.onSelect(selected.isEmpty ? null : selected);
  }

  void _paint(Canvas canvas, Rect area, PdfPage page) {
    final marks = widget.marks.where(
      (mark) => mark.place.part == page.pageNumber - 1,
    );
    if (marks.isEmpty) return;
    final text = _texts[page.pageNumber];
    if (text == null) {
      if (_texts.containsKey(page.pageNumber)) return;
      _texts[page.pageNumber] = null;
      unawaited(
        page
            .loadStructuredText()
            .then((text) {
              if (!mounted) return;
              _texts[page.pageNumber] = text;
              _controller.invalidate();
            })
            .catchError((_) {}),
      );
      return;
    }
    final paint = Paint()
      ..color = BorrdTheme.of(context).accent.withValues(alpha: 0.28)
      ..blendMode = BlendMode.multiply;
    for (final mark in marks) {
      if (findMark(text.fullText, mark) case (final start, final end)) {
        final range = PdfPageTextRange(pageText: text, start: start, end: end);
        for (final line in range.enumerateFragmentBoundingRects()) {
          canvas.drawRect(
            line.bounds.toRectInDocument(page: page, pageRect: area),
            paint,
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return PdfViewer.file(
      widget.path,
      controller: _controller,
      initialPageNumber: widget.start.part + 1,
      params: PdfViewerParams(
        backgroundColor: tokens.fill,
        sizeDelegateProvider: const PdfViewerSizeDelegateProviderLegacy(
          calculateInitialZoom: _firstZoom,
        ),
        pagePaintCallbacks: [_paint],
        onViewerReady: (document, controller) =>
            widget.onReady(_OpenPdf(document, controller)),
        onPageChanged: (page) {
          if (page != null) widget.onPlace(TextPlace(page - 1));
        },
        textSelectionParams: PdfTextSelectionParams(
          showContextMenuAutomatically: false,
          onTextSelectionChange: (selection) => unawaited(_onSelect(selection)),
        ),
        buildContextMenu: (_, _) => null,
        loadingBannerBuilder: (_, _, _) =>
            const Center(child: Empty('Opening the book…')),
        errorBannerBuilder: (_, error, _, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Empty(
              error is PdfPasswordException
                  ? 'This PDF has a password, which borrd cannot open yet.'
                  : 'This PDF could not be opened. The file may be damaged.',
            ),
          ),
        ),
      ),
    );
  }
}
