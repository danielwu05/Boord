import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'screen_size.dart';
import 'side_row.dart';

/// Two columns of equal height, the second a little wider. On phones and
/// tablets they stack, with [first] on top unless [firstOnTopWhenNarrow] is
/// false.
class TwoCol extends StatelessWidget {
  const TwoCol({
    super.key,
    required this.first,
    required this.second,
    this.firstOnTopWhenNarrow = true,
  });

  final Widget first, second;
  final bool firstOnTopWhenNarrow;

  @override
  Widget build(BuildContext context) => _Columns(
    first: first,
    second: second,
    stacked: ScreenSize.of(context).isNarrow,
    firstOnTop: firstOnTopWhenNarrow,
  );
}

const _gap = 16.0;

enum _Column { first, second }

// Its own layout, for two reasons. Both arrangements keep the same children,
// so typed text survives a resize. And unlike IntrinsicHeight, it allows
// children that cannot tell their height in advance, such as scrolling lists.
class _Columns extends SlottedMultiChildRenderObjectWidget<_Column, RenderBox> {
  const _Columns({
    required this.first,
    required this.second,
    required this.stacked,
    required this.firstOnTop,
  });

  final Widget first, second;
  final bool stacked, firstOnTop;

  @override
  Iterable<_Column> get slots => _Column.values;

  @override
  Widget? childForSlot(_Column slot) => slot == _Column.first ? first : second;

  @override
  _RenderColumns createRenderObject(BuildContext context) =>
      _RenderColumns(stacked, firstOnTop);

  @override
  void updateRenderObject(BuildContext context, _RenderColumns renderObject) =>
      renderObject.update(stacked, firstOnTop);
}

class _RenderColumns extends RenderBox
    with
        SlottedContainerRenderObjectMixin<_Column, RenderBox>,
        PlacedChildren<_Column> {
  _RenderColumns(this._stacked, this._firstOnTop);

  bool _stacked, _firstOnTop;

  void update(bool stacked, bool firstOnTop) {
    if (stacked == _stacked && firstOnTop == _firstOnTop) return;
    _stacked = stacked;
    _firstOnTop = firstOnTop;
    markNeedsLayout();
  }

  @override
  Size layoutChildren(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
    PlaceChild? place,
  ) {
    assert(constraints.hasBoundedWidth, 'TwoCol needs a bounded width');
    final first = childForSlot(_Column.first)!;
    final second = childForSlot(_Column.second)!;
    final width = constraints.maxWidth;
    if (_stacked) {
      final (top, bottom) = _firstOnTop ? (first, second) : (second, first);
      final inner = BoxConstraints.tightFor(width: width);
      final above = layoutChild(top, inner).height + _gap;
      final below = layoutChild(bottom, inner).height;
      place?.call(top, Offset.zero);
      place?.call(bottom, Offset(0, above));
      return constraints.constrain(Size(width, above + below));
    }
    final left = (width - _gap) / 2.4;
    final right = width - _gap - left;
    final a = layoutChild(first, BoxConstraints.tightFor(width: left)).height;
    final b = layoutChild(second, BoxConstraints.tightFor(width: right)).height;
    final height = max(a, b);
    if (a != b) {
      final (shorter, itsWidth) = a < b ? (first, left) : (second, right);
      layoutChild(
        shorter,
        BoxConstraints(
          minWidth: itsWidth,
          maxWidth: itsWidth,
          minHeight: height,
        ),
      );
    }
    place?.call(first, Offset.zero);
    place?.call(second, Offset(left + _gap, 0));
    return constraints.constrain(Size(width, height));
  }
}
