import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show SelectableText;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'books.dart';
import 'epub.dart';

/// One part of an EPUB, from [start] on. Give it another key to go elsewhere.
class EpubView extends StatefulWidget {
  const EpubView({
    super.key,
    required this.epub,
    required this.file,
    required this.start,
    required this.scale,
    required this.marks,
    required this.onPlace,
    required this.onSelect,
    required this.onMark,
    required this.onGo,
  });

  final Epub epub;

  /// The name of the book's file, for its pictures.
  final String file;
  final TextPlace start;

  /// How much bigger than the app's text.
  final double scale;
  final List<Highlight> marks;

  /// Gets the first place on screen.
  final ValueChanged<TextPlace> onPlace;
  final ValueChanged<Selected?> onSelect;
  final ValueChanged<Highlight> onMark;
  final ValueChanged<TextPlace> onGo;

  @override
  State<EpubView> createState() => EpubViewState();
}

class EpubViewState extends State<EpubView> {
  static const _center = ValueKey('start');

  final _shown = <int, BuildContext>{};
  int? _selected;

  /// How often the selection in a block was cleared.
  final _clears = <int, int>{};

  /// A text only forgets its selection by being made anew.
  void clearSelection() {
    final block = _selected;
    if (block == null) return;
    setState(() {
      _clears.update(block, (n) => n + 1, ifAbsent: () => 1);
      _selected = null;
    });
  }

  late final int _part = widget.start.part.clamp(
    0,
    widget.epub.parts.length - 1,
  );
  late final EpubPart _text = widget.epub.parts[_part];
  late final int _first = _text.blockAt(widget.start.at);

  /// Where the marks of this part are now.
  late List<(int, int, Highlight)> _marks = _findMarks();

  List<(int, int, Highlight)> _findMarks() => [
    for (final mark in widget.marks)
      if (mark.place.part == _part)
        if (findMark(_text.text, mark) case (final start, final end))
          (start, end, mark),
  ];

  @override
  void didUpdateWidget(EpubView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.marks != widget.marks) _marks = _findMarks();
  }

  bool _onScroll(ScrollNotification scroll) {
    if (scroll is! ScrollEndNotification) return false;
    final view = context.findRenderObject()! as RenderBox;
    final top = view.localToGlobal(Offset.zero).dy;
    int? first;
    _shown.forEach((block, context) {
      if (first != null && block >= first!) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final end = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (end > top + 24) first = block;
    });
    if (first case final first?) {
      widget.onPlace(TextPlace(_part, _text.starts[first]));
    }
    return false;
  }

  void _onSelect(int block, TextSelection selection) {
    if (!selection.isValid || selection.isCollapsed) {
      if (_selected != block) return;
      _selected = null;
      widget.onSelect(null);
      return;
    }
    _selected = block;
    widget.onSelect([
      (
        TextPlace(_part, _text.starts[block] + selection.start),
        selection.textInside(_text.blocks[block].text),
      ),
    ]);
  }

  Widget _block(int i) => _Block(
    key: ValueKey((i, _clears[i] ?? 0)),
    block: _text.blocks[i],
    start: _text.starts[i],
    file: widget.file,
    scale: widget.scale,
    marks: _marks,
    onShown: (context) => _shown[i] = context,
    onGone: (context) {
      if (_shown[i] == context) _shown.remove(i);
    },
    onSelect: (selection) => _onSelect(i, selection),
    onMark: widget.onMark,
  );

  @override
  Widget build(BuildContext context) {
    final parts = widget.epub.parts.length;
    final width = MediaQuery.sizeOf(context).width;
    // Lines of about 70 letters are the easiest to read.
    final em = MediaQuery.textScalerOf(context).scale(17) * widget.scale;
    final side = max(20.0, (width - em * 36) / 2);
    Widget go(String text, int part) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Btn(text, onPressed: () => widget.onGo(TextPlace(part))),
      ),
    );
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Focus(
        autofocus: true,
        child: CustomScrollView(
          primary: true,
          center: _center,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: SliverList.builder(
                itemCount: _first + 1,
                itemBuilder: (context, i) => i < _first
                    ? _block(_first - 1 - i)
                    : _part > 0
                    ? go('Previous part', _part - 1)
                    : const SizedBox(height: 24),
              ),
            ),
            SliverPadding(
              key: _center,
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: SliverList.builder(
                itemCount: _text.blocks.length - _first + 1,
                itemBuilder: (context, i) => i < _text.blocks.length - _first
                    ? _block(_first + i)
                    : _part + 1 < parts
                    ? go('Next part', _part + 1)
                    : const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Empty('This is the end of the book.'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Block extends StatefulWidget {
  const _Block({
    super.key,
    required this.block,
    required this.start,
    required this.file,
    required this.scale,
    required this.marks,
    required this.onShown,
    required this.onGone,
    required this.onSelect,
    required this.onMark,
  });

  final EpubBlock block;

  /// Where the block starts in the text of its part, which [marks] are in.
  final int start;
  final String file;
  final double scale;
  final List<(int, int, Highlight)> marks;

  /// Get the context when the block comes on screen, and when it leaves.
  final ValueChanged<BuildContext> onShown, onGone;
  final ValueChanged<TextSelection> onSelect;
  final ValueChanged<Highlight> onMark;

  @override
  State<_Block> createState() => _BlockState();
}

class _BlockState extends State<_Block> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    widget.onShown(context);
  }

  @override
  void dispose() {
    widget.onGone(context);
    _forgetTaps();
    super.dispose();
  }

  void _forgetTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  TextSpan _spans(TextStyle style) {
    _forgetTaps();
    final tokens = BorrdTheme.of(context);
    final text = widget.block.text, start = widget.start;
    final marks = [
      for (final (from, to, mark) in widget.marks)
        if (to > start && from < start + text.length)
          (max(0, from - start), min(text.length, to - start), mark),
    ];
    final runs = widget.block.runs;
    final cuts = {
      0,
      text.length,
      for (final run in runs) ...[run.start, run.end],
      for (final (from, to, _) in marks) ...[from, to],
    }.toList()..sort();
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i + 1 < cuts.length; i++)
          () {
            final at = cuts[i];
            final inside = runs.where((r) => r.start <= at && at < r.end);
            final mark = marks
                .where((m) => m.$1 <= at && at < m.$2)
                .firstOrNull
                ?.$3;
            TapGestureRecognizer? tap;
            if (mark != null) {
              tap = TapGestureRecognizer()..onTap = () => widget.onMark(mark);
              _taps.add(tap);
            }
            return TextSpan(
              text: text.substring(at, cuts[i + 1]),
              recognizer: tap,
              style: TextStyle(
                fontWeight: inside.any((r) => r.bold) ? FontWeight.w700 : null,
                fontStyle: inside.any((r) => r.italic)
                    ? FontStyle.italic
                    : null,
                backgroundColor: mark == null
                    ? null
                    : tokens.accent.withValues(alpha: 0.24),
                decoration: mark == null || mark.note.isEmpty
                    ? null
                    : TextDecoration.underline,
                decorationColor: tokens.accent,
              ),
            );
          }(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final block = widget.block;
    final size = 17 * widget.scale;
    final text = body(context, size: size).copyWith(height: 1.6);
    Widget selectable(TextStyle style) => SelectableText.rich(
      _spans(style),
      onSelectionChanged: (selection, _) => widget.onSelect(selection),
      // The bar below the book has these actions, and more.
      contextMenuBuilder: null,
    );
    final child = switch (block.kind) {
      EpubKind.text => selectable(text),
      EpubKind.heading => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Semantics(
          header: true,
          child: selectable(
            display(
              context,
              size: size * (const [1.6, 1.4, 1.2][min(block.level, 3) - 1]),
              weight: FontWeight.w700,
            ).copyWith(height: 1.3),
          ),
        ),
      ),
      EpubKind.quote => Container(
        padding: const EdgeInsets.only(left: 14),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: tokens.line, width: 3)),
        ),
        child: selectable(text),
      ),
      EpubKind.item => Padding(
        padding: EdgeInsets.only(left: 18.0 * (min(block.level, 4) - 1)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(size),
              child: ExcludeSemantics(child: Text('•', style: text)),
            ),
            Expanded(child: selectable(text)),
          ],
        ),
      ),
      EpubKind.code => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tokens.fill,
          borderRadius: BorderRadius.circular(tokens.r1),
        ),
        child: selectable(
          text.copyWith(fontFamily: 'JetBrains Mono', fontSize: size * 0.85),
        ),
      ),
      EpubKind.image => _Picture(file: widget.file, block: block),
      EpubKind.rule => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Container(height: 1, color: tokens.line),
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }
}

class _Picture extends ConsumerWidget {
  const _Picture({required this.file, required this.block});

  final String file;
  final EpubBlock block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget said(String text) => Text(
      text,
      style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
    );
    final missing = said(
      block.text.isEmpty ? 'A picture that borrd cannot show' : block.text,
    );
    return switch (ref.watch(epubImageProvider((file, block.image!)))) {
      AsyncData(value: final Uint8List bytes) => Center(
        child: Image.memory(
          bytes,
          semanticLabel: block.text.isEmpty ? null : block.text,
          errorBuilder: (_, _, _) => missing,
        ),
      ),
      AsyncLoading() => const SizedBox(height: 120),
      _ => missing,
    };
  }
}
