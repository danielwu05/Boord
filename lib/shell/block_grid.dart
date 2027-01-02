import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

typedef BlockCell = ({int row, int column, int span});

/// Places blocks of the given [spans] in rows of [columns], in reading order: a
/// block that does not fit beside the one before it starts the next row, and no
/// later one jumps back up. So a block stays in the row it was moved to. A block
/// that [mayFill] and is alone in its row takes the whole row.
List<BlockCell> packBlocks(
  List<int> spans,
  int columns, {
  List<bool>? mayFill,
}) {
  final rows = <List<int>>[];
  final cells = <BlockCell>[];
  var next = columns;
  for (final (i, wanted) in spans.indexed) {
    final span = min(wanted, columns);
    if (next + span > columns) {
      rows.add([]);
      next = 0;
    }
    rows.last.add(i);
    cells.add((row: rows.length - 1, column: next, span: span));
    next += span;
  }
  if (mayFill != null) {
    for (final (row, here) in rows.indexed) {
      if (here.length == 1 && mayFill[here.single]) {
        cells[here.single] = (row: row, column: 0, span: columns);
      }
    }
  }
  return cells;
}

/// Blocks in columns. Those that share a row are equally high. Children need
/// keys, so that they keep their state when they move.
class BlockGrid extends MultiChildRenderObjectWidget {
  const BlockGrid({
    super.key,
    required this.columns,
    required this.spans,
    this.mayFill,
    required super.children,
  }) : assert(spans.length == children.length);

  static const gap = 16.0;

  final int columns;

  /// How many columns each child takes; more than [columns] means all.
  final List<int> spans;

  /// See [packBlocks].
  final List<bool>? mayFill;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBlockGrid(columns, packBlocks(spans, columns, mayFill: mayFill));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderBlockGrid)
        ..columns = columns
        ..cells = packBlocks(spans, columns, mayFill: mayFill);
}

class _CellData extends ContainerBoxParentData<RenderBox> {}

class _RenderBlockGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CellData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CellData> {
  _RenderBlockGrid(this._columns, this._cells);

  int _columns;
  set columns(int value) {
    if (value == _columns) return;
    _columns = value;
    markNeedsLayout();
  }

  List<BlockCell> _cells;
  set cells(List<BlockCell> value) {
    _cells = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CellData) child.parentData = _CellData();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final column = (width - BlockGrid.gap * (_columns - 1)) / _columns;
    double widthOf(int span) => column * span + BlockGrid.gap * (span - 1);

    final children = getChildrenAsList();
    final rows = _cells.isEmpty ? 0 : _cells.map((c) => c.row).reduce(max) + 1;
    final heights = List.filled(rows, 0.0);
    // Measured first, then stretched, since blocks may contain a LayoutBuilder,
    // which cannot tell its height in advance.
    for (final (i, child) in children.indexed) {
      final (:row, column: _, :span) = _cells[i];
      child.layout(
        BoxConstraints.tightFor(width: widthOf(span)),
        parentUsesSize: true,
      );
      heights[row] = max(heights[row], child.size.height);
    }
    final tops = <double>[];
    var y = 0.0;
    for (final height in heights) {
      tops.add(y);
      y += height + BlockGrid.gap;
    }
    for (final (i, child) in children.indexed) {
      final (row: row, column: c, :span) = _cells[i];
      if (child.size.height < heights[row]) {
        child.layout(
          BoxConstraints(
            minWidth: widthOf(span),
            maxWidth: widthOf(span),
            minHeight: heights[row],
          ),
          parentUsesSize: true,
        );
      }
      (child.parentData! as _CellData).offset = Offset(
        c * (column + BlockGrid.gap),
        tops[row],
      );
    }
    size = constraints.constrain(Size(width, max(0, y - BlockGrid.gap)));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
