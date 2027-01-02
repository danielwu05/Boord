import 'package:borrd/ui/ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump.dart';

/// Checks that the page made by [builder] fits at phone, tablet and desktop
/// size with text at 100% and 160%, over the whole length of its scrolling
/// areas, in both directions. The page has to scroll by itself where it needs
/// to.
///
/// Fails on any error while building or drawing, on text that is cut, and on a
/// scrolling area longer than 50 screens. Text may only end in an ellipsis
/// when a tap opens it: in an [ExpandableText], or inside a tappable parent
/// and marked with [OpensInFull].
///
/// [after] runs each time before the check, such as to open a dialog.
Future<void> expectNoOverflowEverywhere(
  WidgetTester tester,
  WidgetBuilder builder, {
  Future<void> Function()? after,
}) async {
  final problems = <String>{};
  for (final size in [phone, tablet, desktop]) {
    for (final scale in [1.0, 1.6]) {
      final at =
          '${size.width.toInt()}x${size.height.toInt()} '
          'at ${(scale * 100).round()}%';
      final previous = FlutterError.onError;
      FlutterError.onError = (details) =>
          problems.add('$at: ${details.exceptionAsString()}');
      try {
        await pumpAt(
          tester,
          Builder(builder: builder),
          size: size,
          textScale: scale,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await after?.call();
        await _PageCheck(tester, (text) => problems.add('$at: $text')).run();
      } finally {
        FlutterError.onError = previous;
      }
    }
  }
  if (problems.isNotEmpty) fail(problems.join('\n'));
}

class _PageCheck {
  _PageCheck(this.tester, this.report);

  final WidgetTester tester;
  final void Function(String problem) report;

  final _seen = <ScrollableState>{};

  Future<void> run() async {
    _checkText();
    await _scrollAll();
  }

  /// Scrolls every area that was not scrolled yet from start to end, and at
  /// each step the areas inside it that came into view.
  Future<void> _scrollAll() async {
    final areas = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .toList();
    for (final area in areas) {
      if (!_seen.add(area) || !area.mounted) continue;
      if (!area.position.hasContentDimensions) continue;
      if (area.position.minScrollExtent == area.position.maxScrollExtent) {
        continue;
      }
      await _jump(area, area.position.minScrollExtent);
      for (var screens = 1; area.mounted; screens++) {
        final position = area.position;
        if (position.pixels >= position.maxScrollExtent) break;
        // A bound, so that an endless list cannot hang the test.
        if (screens == 50) {
          report('a scrolling area is longer than 50 screens');
          break;
        }
        await _jump(
          area,
          (position.pixels + position.viewportDimension).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
    }
  }

  Future<void> _jump(ScrollableState area, double to) async {
    area.position.jumpTo(to);
    await tester.pump();
    // Text that is new on the screen finds out in one frame that it is cut,
    // and becomes tappable in the next.
    await tester.pump();
    _checkText();
    await _scrollAll();
  }

  void _checkText() {
    for (final element in tester.allElements.toList()) {
      if (element is! RenderObjectElement) continue;
      final paragraph = element.renderObject;
      if (paragraph is! RenderParagraph || !paragraph.hasSize) continue;
      final problem = _problem(element, paragraph);
      if (problem != null) {
        report('"${paragraph.text.toPlainText()}" $problem');
      }
    }
  }

  String? _problem(Element element, RenderParagraph paragraph) {
    final clip = _clipOf(paragraph);
    if (clip == _Clip.hidden) return null;
    final text = paragraph.textSize, box = paragraph.size;
    if (text.width > box.width + 0.5 || text.height > box.height + 0.5) {
      return 'needs $text but gets $box';
    }
    if (paragraph.didExceedMaxLines) {
      if (paragraph.overflow != TextOverflow.ellipsis) {
        return 'is cut without an ellipsis';
      }
      if (!_opensOnTap(element)) return 'is cut and no tap opens it';
    }
    return clip == _Clip.cut ? 'is cut by a parent that clips' : null;
  }
}

/// Whether the text of [element] is in an [ExpandableText] that reacts to
/// taps, or in an [OpensInFull] with something tappable around it.
bool _opensOnTap(Element element) {
  var tappable = false, marked = false, opens = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Pressable && widget.onTap != null) {
      tappable = true;
      opens = marked;
    } else if (widget is ExpandableText) {
      opens = tappable;
    } else if (widget is OpensInFull) {
      marked = true;
    }
    return !opens;
  });
  return opens;
}

enum _Clip { none, cut, hidden }

/// Follows the drawn text up to the window, through every parent that clips.
/// What a scrolling area hides does not count, because it can be scrolled to.
_Clip _clipOf(RenderParagraph paragraph) {
  final length = paragraph.text.toPlainText().length;
  final boxes = paragraph
      .getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: length))
      .map((box) => box.toRect());
  var cut = false;
  var rect = boxes.isEmpty
      ? Offset.zero & paragraph.size
      : boxes
            .reduce((a, b) => a.expandToInclude(b))
            .intersect(Offset.zero & paragraph.size);
  RenderObject child = paragraph;
  for (
    var parent = child.parent;
    parent != null;
    child = parent, parent = parent.parent
  ) {
    if (!parent.paintsChild(child)) return _Clip.hidden;
    final clip = parent.describeApproximatePaintClip(child);
    final transform = Matrix4.identity();
    parent.applyPaintTransform(child, transform);
    rect = MatrixUtils.transformRect(transform, rect);
    if (parent is RenderAbstractViewport) {
      rect = rect.intersect(parent.paintBounds);
      if (rect.width <= 0 || rect.height <= 0) return _Clip.hidden;
    } else if (clip != null &&
        (rect.left < clip.left - 0.5 ||
            rect.top < clip.top - 0.5 ||
            rect.right > clip.right + 0.5 ||
            rect.bottom > clip.bottom + 0.5)) {
      cut = true;
    }
  }
  return cut ? _Clip.cut : _Clip.none;
}
