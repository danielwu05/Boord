import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'block_grid.dart';
import 'module.dart';
import 'nav.dart';
import 'page_blocks.dart';
import 'page_top.dart';
import 'problem.dart';
import 'registry.dart';

/// A page of blocks, which the user can move, resize, hide and add. Every
/// change is saved at once.
class BlockPage extends ConsumerStatefulWidget {
  const BlockPage(this.page, {super.key});

  final PageDef page;

  @override
  ConsumerState<BlockPage> createState() => _BlockPageState();
}

class _BlockPageState extends ConsumerState<BlockPage> {
  bool _editing = false;
  String? _problem;

  /// The block being dragged, and the layout until it is dropped.
  String? _dragged;
  PageLayout? _draft;

  /// The blocks that just made way. They do not again until the pointer has
  /// left them, or blocks of different sizes would keep swapping.
  Set<String> _passed = const {};
  bool _waitsForLayout = false;
  Offset _pointer = Offset.zero;
  EdgeDraggingAutoScroller? _scroller;

  // Kept while editing starts and ends and while blocks move, so that what was
  // typed in them stays.
  final _cells = <String, GlobalKey>{};
  final _contents = <String, GlobalKey>{};

  String get _id => widget.page.id;

  PageBlocks get _view => _draft == null
      ? ref.read(pageBlocksProvider(_id))
      : PageBlocks(
          _id,
          ref.read(blocksProvider(_id)),
          _draft,
          privateHidden: ref.read(privateHiddenProvider),
        );

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  void _save(PageLayout? layout) {
    if (layout == null) return;
    PageLayout? stored;
    for (final other in ref.read(pageLayoutsProvider)) {
      if (other.page == _id) stored = other;
    }
    String? problem;
    try {
      ref
          .read(pageLayoutRepoProvider)
          .save(
            layout,
            base: stored ?? PageLayout(page: _id),
            message: 'Changed the layout of ${widget.page.title}',
          );
    } catch (e) {
      problem = 'The layout could not be saved, so it is as it was. $e';
    }
    if (problem != _problem) setState(() => _problem = problem);
  }

  void _startDrag(String key, Offset pointer) {
    _pointer = pointer;
    final scrollable = Scrollable.maybeOf(context);
    _scroller = scrollable == null
        ? null
        : EdgeDraggingAutoScroller(
            scrollable,
            onScrollViewScrolled: () {
              _drop();
              _scrollAtEdge();
            },
            velocityScalar: 30,
          );
    setState(() {
      _dragged = key;
      _passed = const {};
      _draft = null;
    });
  }

  void _drag(Offset pointer) {
    if (_dragged == null) return;
    _pointer = pointer;
    _drop();
    _scrollAtEdge();
  }

  void _scrollAtEdge() => _scroller?.startAutoScrollIfNecessary(
    Rect.fromCenter(center: _pointer, width: 1, height: 100),
  );

  static Rect? _rectOf(BuildContext? context) {
    final box = context?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  /// Moves the dragged block to the place under the pointer.
  void _drop() {
    final dragged = _dragged;
    if (dragged == null || _waitsForLayout) return;
    final shown = _view.shown;
    final rects = [
      for (final block in shown) _rectOf(_cells[block.key]?.currentContext),
    ];
    final from = shown.indexWhere((block) => block.key == dragged);
    var at = rects.indexWhere((rect) => rect?.contains(_pointer) ?? false);
    if (at < 0) {
      // Beside or below the blocks: after the last one before the pointer.
      at = rects.lastIndexWhere(
        (rect) =>
            rect != null &&
            (rect.bottom <= _pointer.dy ||
                rect.top <= _pointer.dy && rect.right <= _pointer.dx),
      );
      if (at < 0) {
        _passed = const {};
        return;
      }
      // Coming from below, that is the place of the block after it.
      if (at < from) at++;
    }
    // A block as wide as the page passes the whole row, which it would split.
    final row = {shown[at].key};
    final width = from < 0 ? 0 : rects[from]?.width ?? 0;
    if (width >= (context.size?.width ?? 0) - 1) {
      final top = rects[at]?.top;
      final step = at > from ? 1 : -1;
      for (
        var i = at + step;
        i >= 0 && i < rects.length && i != from && rects[i]?.top == top;
        i += step
      ) {
        at = i;
      }
      row.addAll([
        for (final (i, rect) in rects.indexed)
          if (i != from && rect?.top == top) shown[i].key,
      ]);
    }
    final key = shown[at].key;
    if (!_passed.contains(key)) _passed = const {};
    if (key == dragged || _passed.contains(key)) return;
    setState(() {
      _draft = _view.moveTo(dragged, key);
      _passed = row;
      _waitsForLayout = true;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _waitsForLayout = false,
    );
  }

  void _endDrag() {
    _scroller?.stopAutoScroll();
    _scroller = null;
    if (_dragged == null) return;
    _save(_draft);
    setState(() {
      _dragged = _draft = null;
      _passed = const {};
    });
  }

  void _stopEditing() {
    _endDrag();
    setState(() {
      _editing = false;
      _problem = null;
    });
  }

  /// Adds a block at the end of the page and scrolls to it.
  void _show(String key) {
    _save(_view.show(key));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final added = _cells[key]?.currentContext;
      if (added == null || !added.mounted) return;
      Scrollable.ensureVisible(
        added,
        alignment: 0.5,
        duration: const Duration(milliseconds: 250),
      );
    });
  }

  Future<void> _add() async {
    final key = await showBorrdDialog<String>(
      context,
      title: 'Add a widget',
      builder: (_) => _AddList(pageId: _id),
    );
    if (key != null && mounted) _show(key);
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(pageBlocksProvider(_id))
      ..watch(blocksProvider(_id));
    final view = _view;
    final size = ScreenSize.of(context);
    final columns = switch (size) {
      ScreenSize.phone => 1,
      ScreenSize.tablet => 2,
      ScreenSize.desktop => 3,
      ScreenSize.wide => 4,
    };
    final canEdit =
        widget.page.editable &&
        (view.shown.isNotEmpty || view.hidden.isNotEmpty);
    final editing = _editing && canEdit;
    final header = widget.page.header;

    return OnBack(
      onBack: editing ? _stopEditing : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageTopActions(
            actions: [
              if (editing) ...[
                Text(
                  'Drag the dots to move, S, M, L to resize',
                  style: body(
                    context,
                    size: 13.6,
                    color: BorrdTheme.of(context).mute,
                  ),
                ),
                Btn('Add widget', icon: Icons.add, onPressed: _add),
              ],
              if (canEdit)
                Btn(
                  editing ? 'Done' : 'Edit layout',
                  primary: editing,
                  onPressed: editing
                      ? _stopEditing
                      : () => setState(() => _editing = true),
                ),
            ],
            child: header == null
                ? PageTop(title: widget.page.title)
                : Builder(builder: header),
          ),
          if (_problem case final problem?) Problem(problem),
          if (view.shown.isEmpty && !editing)
            Empty(
              canEdit
                  ? 'Every block is hidden. Press Edit layout to add one.'
                  : 'Nothing here yet.',
            ),
          BlockGrid(
            columns: columns,
            spans: view.spans(columns),
            // Two columns leave gaps beside small blocks that nobody chose to
            // be small.
            mayFill: size == ScreenSize.tablet
                ? [
                    for (final block in view.shown)
                      view.chosenSize(block) == null,
                  ]
                : null,
            children: [
              for (final (i, block) in view.shown.indexed)
                KeyedSubtree(
                  key: _cells[block.key] ??= GlobalKey(),
                  child: _cell(
                    context,
                    view,
                    block,
                    editing: editing,
                    columns: columns,
                    first: i == 0,
                    last: i == view.shown.length - 1,
                  ),
                ),
            ],
          ),
          if (editing)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _HiddenBlocks(
                blocks: view.hidden,
                onShow: (block) => _show(block.key),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    PageBlocks view,
    BlockDef block, {
    required bool editing,
    required int columns,
    required bool first,
    required bool last,
  }) {
    final content = KeyedSubtree(
      key: _contents[block.key] ??= GlobalKey(),
      child: Builder(builder: block.builder),
    );
    if (!editing) return content;
    final tokens = BorrdTheme.of(context);
    return Opacity(
      opacity: block.key == _dragged ? 0.45 : 1,
      child: Framed(
        borderColor: tokens.accent,
        borderWidth: 1.5,
        dashed: true,
        radius: tokens.r3,
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            _Handle(
              block: block,
              size: view.sizeOf(block),
              vertical: columns == 1,
              onUp: switch (view.moveRow(block.key, columns, down: false)) {
                final layout? => () => _save(layout),
                null => null,
              },
              onDown: switch (view.moveRow(block.key, columns, down: true)) {
                final layout? => () => _save(layout),
                null => null,
              },
              onEarlier: first
                  ? null
                  : () => _save(_view.moveBy(block.key, -1)),
              onLater: last ? null : () => _save(_view.moveBy(block.key, 1)),
              onResize: (size) => _save(_view.resize(block.key, size)),
              onHide: () => _save(_view.hide(block.key)),
              onDragStart: (at) => _startDrag(block.key, at),
              onDrag: _drag,
              onDragEnd: _endDrag,
            ),
            // Only the layout can be changed now.
            ExcludeFocus(child: IgnorePointer(child: content)),
          ],
        ),
      ),
    );
  }
}

/// The controls above a block while the layout is edited.
class _Handle extends StatelessWidget {
  const _Handle({
    required this.block,
    required this.size,
    required this.vertical,
    required this.onUp,
    required this.onDown,
    required this.onEarlier,
    required this.onLater,
    required this.onResize,
    required this.onHide,
    required this.onDragStart,
    required this.onDrag,
    required this.onDragEnd,
  });

  final BlockDef block;
  final BlockSize size;
  final bool vertical;
  final VoidCallback? onUp, onDown, onEarlier, onLater;
  final VoidCallback onHide, onDragEnd;
  final ValueChanged<BlockSize> onResize;
  final ValueChanged<Offset> onDragStart, onDrag;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: block.title,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // The buttons beside it do the same for keyboards and screen readers.
          ExcludeSemantics(
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: RawGestureDetector(
                key: ValueKey('grip ${block.key}'),
                behavior: HitTestBehavior.opaque,
                gestures: {
                  _GripRecognizer:
                      GestureRecognizerFactoryWithHandlers<_GripRecognizer>(
                        _GripRecognizer.new,
                        (grip) => grip
                          ..dragStartBehavior = DragStartBehavior.down
                          ..onStart = ((d) => onDragStart(d.globalPosition))
                          ..onUpdate = ((d) => onDrag(d.globalPosition))
                          ..onEnd = ((_) => onDragEnd()),
                      ),
                },
                child: Framed(
                  color: tokens.fill,
                  borderColor: tokens.line,
                  radius: tokens.r2,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(
                      Icons.drag_indicator,
                      size: 20,
                      color: tokens.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconBtn(
            vertical ? Icons.arrow_upward : Icons.arrow_back,
            label: 'Move ${block.title} earlier',
            small: true,
            onPressed: onEarlier,
          ),
          IconBtn(
            vertical ? Icons.arrow_downward : Icons.arrow_forward,
            label: 'Move ${block.title} later',
            small: true,
            onPressed: onLater,
          ),
          if (!vertical) ...[
            IconBtn(
              Icons.arrow_upward,
              label: 'Move ${block.title} up',
              small: true,
              onPressed: onUp,
            ),
            IconBtn(
              Icons.arrow_downward,
              label: 'Move ${block.title} down',
              small: true,
              onPressed: onDown,
            ),
          ],
          JoinSegments(
            child: Seg(
              options: [for (final size in BlockSize.values) (size, size.code)],
              value: size,
              onChanged: onResize,
            ),
          ),
          Btn('Hide', small: true, onPressed: onHide),
        ],
      ),
    );
  }
}

/// Drags from the first touch, before the page can start to scroll.
class _GripRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _HiddenBlocks extends StatelessWidget {
  const _HiddenBlocks({required this.blocks, required this.onShow});

  final List<BlockDef> blocks;
  final ValueChanged<BlockDef> onShow;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final style = body(context, size: 13.6, color: tokens.mute);
    return Framed(
      borderColor: tokens.line,
      borderWidth: 2,
      dashed: true,
      radius: tokens.r3,
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            blocks.isEmpty
                ? 'Every block is on the page. Hide one to see it here.'
                : 'Hidden blocks:',
            style: style,
          ),
          for (final block in blocks)
            Btn(
              block.title,
              icon: Icons.add,
              small: true,
              onPressed: () => onShow(block),
            ),
        ],
      ),
    );
  }
}

class _AddList extends ConsumerWidget {
  const _AddList({required this.pageId});

  final String pageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocks = ref.watch(pageBlocksProvider(pageId)).hidden;
    if (blocks.isEmpty) {
      return const Empty(
        'Every widget is already on this page. Hide one and it shows up here.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final block in blocks)
          ListRow(
            leading: Icon(
              Icons.add,
              size: 20,
              color: BorrdTheme.of(context).ink,
            ),
            text: block.title,
            onTap: () => Navigator.pop(context, block.key),
          ),
      ],
    );
  }
}
