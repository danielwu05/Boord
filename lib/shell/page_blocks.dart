import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import 'block_grid.dart';
import 'module.dart';
import 'registry.dart';

/// A page's blocks as the user arranged them. The methods that change
/// something return the layout to save with `pageLayoutRepoProvider`.
///
/// Whatever a stored layout says about blocks that are private and hidden now,
/// or that this version of borrd does not have, is kept.
class PageBlocks {
  factory PageBlocks(
    String page,
    List<BlockDef> blocks,
    PageLayout? stored, {
    bool privateHidden = false,
  }) {
    final layout = stored ?? PageLayout(page: page);
    final byKey = {for (final block in blocks) block.key: block};
    final order = {
      ...layout.order,
      for (final block in blocks)
        if (!block.startsHidden) block.key,
    }.toList();
    bool visible(BlockDef block) => !privateHidden || !block.private;
    final shown = [
      for (final key in order)
        if (byKey[key] case final block?
            when visible(block) && !layout.hidden.contains(key))
          block,
    ];
    return PageBlocks._(
      layout,
      order,
      List.unmodifiable(shown),
      List.unmodifiable(
        blocks.where((block) => visible(block) && !shown.contains(block)),
      ),
    );
  }

  PageBlocks._(this._layout, this._order, this.shown, this.hidden);

  final PageLayout _layout;

  /// Every key that has a place, including those that are not [shown].
  final List<String> _order;

  /// The blocks on the page, first to last.
  final List<BlockDef> shown;

  /// The blocks that the user can add.
  final List<BlockDef> hidden;

  /// The size the user chose, or null.
  BlockSize? chosenSize(BlockDef block) =>
      BlockSize.fromCode(_layout.sizes[block.key]);

  BlockSize sizeOf(BlockDef block) => chosenSize(block) ?? block.defaultSize;

  PageLayout resize(String key, BlockSize size) =>
      _layout.copyWith(sizes: {..._layout.sizes, key: size.code});

  /// Leaves the order alone, so that it does not overwrite one that another
  /// device changes at the same time.
  PageLayout hide(String key) =>
      _layout.copyWith(hidden: {..._layout.hidden, key}.toList());

  /// Puts a hidden block at the end of the page, or [first], or where it was
  /// before with [inOldPlace].
  PageLayout show(String key, {bool first = false, bool inOldPlace = false}) =>
      _layout.copyWith(
        order: first
            ? {key, ..._order}.toList()
            : inOldPlace && _order.contains(key)
            ? _layout.order
            : ([..._order]
                ..remove(key)
                ..add(key)),
        hidden: [
          for (final other in _layout.hidden)
            if (other != key) other,
        ],
      );

  /// Puts a block in the place of [target], which makes way.
  PageLayout moveTo(String key, String target) {
    final place = _order.indexOf(target);
    return _layout.copyWith(
      order: [..._order]
        ..remove(key)
        ..insert(place, key),
    );
  }

  /// How many of [columns] each of the [shown] blocks takes.
  List<int> spans(int columns) => [
    for (final block in shown)
      switch (sizeOf(block)) {
        BlockSize.small => 1,
        BlockSize.medium => 2,
        BlockSize.large => columns,
      },
  ];

  /// Moves a block to the row above, or the one below with [down], when the
  /// page has [columns]. Null when there is no such row.
  PageLayout? moveRow(String key, int columns, {required bool down}) {
    final cells = packBlocks(spans(columns), columns);
    final from = shown.indexWhere((block) => block.key == key);
    if (from < 0) return null;
    final row = cells[from].row + (down ? 1 : -1);
    final there = [
      for (final (i, cell) in cells.indexed)
        if (cell.row == row) i,
    ];
    if (there.isEmpty) return null;
    // The one it is nearest to, or past the whole row when it needs one.
    final target = cells[from].span == columns
        ? (down ? there.last : there.first)
        : there.lastWhere(
            (i) => cells[i].column <= cells[from].column,
            orElse: () => there.first,
          );
    return moveTo(key, shown[target].key);
  }

  /// Moves a block [steps] places among the shown ones, or returns null when it
  /// cannot go further.
  PageLayout? moveBy(String key, int steps) {
    final from = shown.indexWhere((block) => block.key == key);
    final to = from + steps;
    if (from < 0 || to < 0 || to >= shown.length) return null;
    return moveTo(key, shown[to].key);
  }
}

/// A page's blocks in the user's order. To change a layout in the same commit
/// as something else, save what the methods of [PageBlocks] return.
final pageBlocksProvider = Provider.family<PageBlocks, String>((ref, pageId) {
  PageLayout? stored;
  for (final layout in ref.watch(pageLayoutsProvider)) {
    if (layout.page == pageId) stored = layout;
  }
  return PageBlocks(
    pageId,
    ref.watch(blocksProvider(pageId)),
    stored,
    privateHidden: ref.watch(privateHiddenProvider),
  );
});
