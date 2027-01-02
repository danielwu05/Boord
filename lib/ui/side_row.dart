import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

enum SideRowSlot { leading, main, trailing }

/// Leading, main and trailing content on one line. The main part takes the
/// space that is left. When that is less than [minMain], the trailing part
/// moves to a line of its own, with [runEnd] below it. A main part that needs
/// less than [minMain] counts with what it needs, unless [strict] is set. With
/// [runAtEnd], the trailing part is at the end of its own line as well. With
/// [atTop], it is at the top of a shared line rather than in the middle.
class SideRow
    extends SlottedMultiChildRenderObjectWidget<SideRowSlot, RenderBox> {
  const SideRow({
    super.key,
    this.leading,
    required this.main,
    this.trailing,
    this.gap = 10,
    this.runGap = 4,
    this.runEnd = 0,
    this.strict = false,
    this.runAtEnd = false,
    this.atTop = false,
    required this.minMain,
  });

  final Widget? leading, trailing;
  final Widget main;
  final double gap, runGap, runEnd, minMain;
  final bool strict, runAtEnd, atTop;

  @override
  Iterable<SideRowSlot> get slots => SideRowSlot.values;

  @override
  Widget? childForSlot(SideRowSlot slot) => switch (slot) {
    SideRowSlot.leading => leading,
    SideRowSlot.main => main,
    SideRowSlot.trailing => trailing,
  };

  @override
  SlottedContainerRenderObjectMixin<SideRowSlot, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderSideRow(this);

  @override
  void updateRenderObject(
    BuildContext context,
    SlottedContainerRenderObjectMixin<SideRowSlot, RenderBox> renderObject,
  ) => (renderObject as _RenderSideRow).config = this;
}

class _RenderSideRow extends RenderBox
    with
        SlottedContainerRenderObjectMixin<SideRowSlot, RenderBox>,
        PlacedChildren<SideRowSlot> {
  _RenderSideRow(this._config);

  SideRow _config;

  set config(SideRow config) {
    final old = _config;
    _config = config;
    if (config.gap != old.gap ||
        config.runGap != old.runGap ||
        config.runEnd != old.runEnd ||
        config.minMain != old.minMain ||
        config.strict != old.strict ||
        config.runAtEnd != old.runAtEnd ||
        config.atTop != old.atTop) {
      markNeedsLayout();
    }
  }

  @override
  Size layoutChildren(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
    PlaceChild? place,
  ) {
    final width = constraints.maxWidth;
    final leading = childForSlot(SideRowSlot.leading);
    final main = childForSlot(SideRowSlot.main)!;
    final trailing = childForSlot(SideRowSlot.trailing);

    final lead = leading == null
        ? Size.zero
        : layoutChild(leading, BoxConstraints(maxWidth: width / 2));
    final start = lead.width == 0 ? 0.0 : lead.width + _config.gap;
    final free = max(0.0, width - start);
    final trail = trailing == null
        ? Size.zero
        : layoutChild(trailing, BoxConstraints(maxWidth: width));
    final end = trail.width == 0 ? 0.0 : trail.width + _config.gap;

    final needed = _config.strict
        ? _config.minMain
        : min(_config.minMain, main.getMaxIntrinsicWidth(double.infinity));
    final oneLine = end == 0 || end + needed <= free;
    final mainWidth = oneLine ? max(0.0, free - end) : free;
    final mid = layoutChild(
      main,
      BoxConstraints(
        minWidth: mainWidth.isFinite ? mainWidth : 0,
        maxWidth: mainWidth,
      ),
    );

    var line = max(lead.height, mid.height);
    // Extra height from the parent goes around a single line.
    if (oneLine) line = max(line, max(trail.height, constraints.minHeight));
    final size = Size(
      width.isFinite ? width : start + mid.width + end,
      oneLine ? line : line + _config.runGap + trail.height + _config.runEnd,
    );
    if (place != null) {
      if (leading != null) place(leading, Offset(0, (line - lead.height) / 2));
      place(main, Offset(start, (line - mid.height) / 2));
      if (trailing != null) {
        place(
          trailing,
          oneLine
              ? Offset(
                  size.width - trail.width,
                  _config.atTop ? 0 : (line - trail.height) / 2,
                )
              : Offset(
                  _config.runAtEnd
                      ? size.width - trail.width
                      : (trail.width <= free ? start : 0),
                  line + _config.runGap,
                ),
        );
      }
    }
    return constraints.constrain(size);
  }

  @override
  double computeMinIntrinsicWidth(double height) => children
      .map((child) => child.getMinIntrinsicWidth(double.infinity))
      .fold(0, max);

  @override
  double computeMaxIntrinsicWidth(double height) {
    final widths = [
      for (final child in children)
        if (child.getMaxIntrinsicWidth(double.infinity) case final w when w > 0)
          w,
    ];
    return widths.fold(0.0, (sum, w) => sum + w) +
        _config.gap * max(0, widths.length - 1);
  }
}

typedef PlaceChild = void Function(RenderBox child, Offset offset);

/// What a layout with a few named children needs besides its own arithmetic.
mixin PlacedChildren<S>
    on RenderBox, SlottedContainerRenderObjectMixin<S, RenderBox> {
  /// Measures the children and, with [place], puts them in position.
  Size layoutChildren(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
    PlaceChild? place,
  );

  Offset _offsetOf(RenderBox child) =>
      (child.parentData! as BoxParentData).offset;

  @override
  void performLayout() => size = layoutChildren(
    constraints,
    ChildLayoutHelper.layoutChild,
    (child, offset) => (child.parentData! as BoxParentData).offset = offset,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      layoutChildren(constraints, ChildLayoutHelper.dryLayoutChild, null);

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(child, offset + _offsetOf(child));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      children.any(
        (child) => result.addWithPaintOffset(
          offset: _offsetOf(child),
          position: position,
          hitTest: (result, position) =>
              child.hitTest(result, position: position),
        ),
      );
}
