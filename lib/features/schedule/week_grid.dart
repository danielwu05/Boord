import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/tags.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'schedule_edits.dart';
import 'schedule_text.dart';

/// The week by the hour. Blocks at the same time stand side by side.
class WeekGrid extends StatefulWidget {
  const WeekGrid({
    super.key,
    required this.blocks,
    required this.weekStart,
    required this.today,
    required this.time24,
    required this.copies,
    required this.onTap,
    this.onAdd,
    this.onDrop,
  });

  final List<ScheduleBlock> blocks;

  /// Weekdays, Monday is 0.
  final int weekStart, today;
  final bool time24;

  /// Whether dragging copies also without the Alt key.
  final bool copies;

  final ValueChanged<ScheduleBlock> onTap;

  /// Makes empty hours tappable.
  final void Function(int day, int hour)? onAdd;

  /// Makes blocks draggable. Called with the block at its new place, once, at
  /// the end of a drag.
  final void Function(
    ScheduleBlock from,
    ScheduleBlock to, {
    required bool copy,
  })?
  onDrop;

  @override
  State<WeekGrid> createState() => _WeekGridState();
}

typedef _Drag = ({
  ScheduleBlock from,

  /// The hour of the block that the pointer holds, from 0.
  int held,
  bool copy,
  ScheduleBlock to,
});

class _WeekGridState extends State<WeekGrid> {
  final _area = GlobalKey();
  Offset _down = Offset.zero;
  _Drag? _drag;

  late double _rowHeight, _columnWidth;
  late int _first, _last;

  (int column, int hour) _cellAt(Offset global) {
    final box = _area.currentContext!.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(global);
    return (
      (at.dx / _columnWidth).floor().clamp(0, 6),
      _first + (at.dy / _rowHeight).floor(),
    );
  }

  void _start(ScheduleBlock block) {
    final (_, hour) = _cellAt(_down);
    setState(
      () => _drag = (
        from: block,
        held: (hour - block.hour).clamp(0, block.length - 1),
        copy: widget.copies || HardwareKeyboard.instance.isAltPressed,
        to: block,
      ),
    );
  }

  void _move(Offset global) {
    final drag = _drag;
    if (drag == null) return;
    final (column, hour) = _cellAt(global);
    final to = drag.from.copyWith(
      day: (widget.weekStart + column) % 7,
      // A block that runs past midnight can stay as late as it is.
      hour: (hour - drag.held).clamp(
        _first,
        max(drag.from.hour, _last - drag.from.length),
      ),
    );
    if (to == drag.to) return;
    setState(
      () => _drag = (from: drag.from, held: drag.held, copy: drag.copy, to: to),
    );
  }

  void _end() {
    final drag = _drag;
    if (drag == null) return;
    setState(() => _drag = null);
    if (drag.to != drag.from) {
      widget.onDrop?.call(drag.from, drag.to, copy: drag.copy);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final labels = scaler.scale(widget.time24 ? 44 : 56);
    _rowHeight = scaler.scale(44);
    // Blocks made elsewhere may lie outside the usual hours.
    _first = widget.blocks.fold(firstHour, (h, b) => min(h, b.hour));
    _last = widget.blocks.fold(
      lastHour,
      (h, b) => max(h, min(24, b.hour + b.length)),
    );
    return LayoutBuilder(
      builder: (context, box) {
        _columnWidth = (box.maxWidth - labels) / 7;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(width: labels),
                for (var i = 0; i < 7; i++)
                  Expanded(child: _heading((widget.weekStart + i) % 7)),
              ],
            ),
            SizedBox(
              height: (_last - _first) * _rowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: labels,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var hour = _first; hour < _last; hour++)
                          SizedBox(
                            height: _rowHeight,
                            child: Text(
                              hourText(hour, time24: widget.time24),
                              style: body(
                                context,
                                size: 11.5,
                                color: tokens.mute,
                              ).copyWith(height: 1),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(key: _area, children: _contents()),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _heading(int day) {
    final tokens = BorrdTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        shortWeekday(day),
        textAlign: TextAlign.center,
        style: display(
          context,
          size: 12.8,
          weight: FontWeight.w700,
          color: day == widget.today ? tokens.accent : tokens.ink,
        ),
      ),
    );
  }

  List<Widget> _contents() {
    final tokens = BorrdTheme.of(context);
    final add = widget.onAdd;
    final drag = _drag;
    final moving = drag != null && !drag.copy ? drag.from.id : null;
    final lanes = {
      for (var day = 0; day < 7; day++)
        ...lanesFor(widget.blocks.where((b) => b.day == day && b.id != moving)),
    };
    final held = widget.blocks.where((b) => b.id == moving);
    return [
      for (var hour = _first; hour < _last; hour++)
        Positioned(
          key: ValueKey('line $hour'),
          left: 0,
          right: 0,
          top: (hour - _first) * _rowHeight,
          height: 1,
          child: ColoredBox(color: tokens.line),
        ),
      if (add != null)
        for (var column = 0; column < 7; column++)
          for (var hour = _first; hour < _last; hour++)
            _emptyHour((widget.weekStart + column) % 7, column, hour, add),
      for (final block in widget.blocks)
        if (block.id != moving) _placed(block, lanes[block.id]!),
      // On top. The key keeps the gesture alive while the block moves.
      for (final _ in held) _placed(drag!.to, (lane: 0, of: 1), held: true),
      if (drag != null && drag.copy)
        _placed(drag.to, (lane: 0, of: 1), held: true, ghost: true),
    ];
  }

  Widget _emptyHour(
    int day,
    int column,
    int hour,
    void Function(int day, int hour) add,
  ) => Positioned(
    key: ValueKey('empty $day $hour'),
    left: column * _columnWidth,
    width: _columnWidth,
    top: (hour - _first) * _rowHeight,
    height: _rowHeight,
    // "+ Block" does the same without a hundred stops on the way.
    child: ExcludeFocus(
      child: Pressable(
        onTap: () => add(day, hour),
        label:
            'Add a block on ${longWeekday(day)} at '
            '${hourText(hour, time24: widget.time24)}',
        builder: (context, active) => ColoredBox(
          color: active ? BorrdTheme.of(context).fill : const Color(0x00000000),
        ),
      ),
    ),
  );

  Widget _placed(
    ScheduleBlock block,
    ({int lane, int of}) lane, {
    bool held = false,
    bool ghost = false,
  }) {
    final column = (block.day - widget.weekStart + 7) % 7;
    // Clear of the lines around it.
    const beside = 4.0, above = 4.0;
    final width = (_columnWidth - 2 * beside) / lane.of;
    final end = min(_last, block.hour + block.length);
    Widget child = _BlockBox(
      block: block,
      time24: widget.time24,
      held: held,
      onTap: () => widget.onTap(block),
    );
    if (ghost) {
      child = IgnorePointer(child: ExcludeSemantics(child: child));
    } else if (widget.onDrop != null) {
      child = RawGestureDetector(
        gestures: {
          _DragAtOnce: GestureRecognizerFactoryWithHandlers<_DragAtOnce>(
            _DragAtOnce.new,
            (drag) => drag
              ..onDown = ((d) => _down = d.globalPosition)
              ..onStart = ((_) => _start(block))
              ..onUpdate = ((d) => _move(d.globalPosition))
              ..onEnd = ((_) => _end())
              ..onAbort = () {
                if (_drag != null) setState(() => _drag = null);
              },
          ),
        },
        child: child,
      );
    }
    return Positioned(
      key: ValueKey(ghost ? 'copy' : 'block ${block.id}'),
      left: column * _columnWidth + beside + lane.lane * width,
      width: width - (lane.lane < lane.of - 1 ? 2 : 0),
      top: (block.hour - _first) * _rowHeight + above,
      height: (end - block.hour) * _rowHeight - 2 * above + 1,
      child: child,
    );
  }
}

/// Starts before the page begins to scroll, since blocks that are being edited
/// are there to be dragged.
class _DragAtOnce extends PanGestureRecognizer {
  static const _slop = 6.0;

  /// Called before [onEnd] when the system takes the pointer away.
  VoidCallback? onAbort;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) onAbort?.call();
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > _slop;
}

class _BlockBox extends ConsumerWidget {
  const _BlockBox({
    required this.block,
    required this.time24,
    required this.held,
    required this.onTap,
  });

  final ScheduleBlock block;
  final bool time24, held;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final review = block.reviews == BlockReviews.window;
    final tags = ref.watch(tagsProvider);
    final time = blockTime(block, time24: time24);
    final radius = min(tokens.r2, 8.0);
    final color = review && block.tags.isEmpty
        ? tokens.accent
        : colorOfTags(context, block.tags, tags);
    final name = body(
      context,
      size: 11.5,
      weight: FontWeight.w700,
    ).copyWith(height: 1.2);
    return Pressable(
      onTap: onTap,
      label: [
        blockName(block),
        longWeekday(block.day),
        time,
        ...blockFacts(block, tags),
      ].join(', '),
      radius: radius,
      builder: (context, active) => Opacity(
        opacity: held ? 0.75 : 1,
        child: Framed(
          color: Color.alphaBlend(
            color.withValues(alpha: active ? 0.3 : 0.16),
            tokens.card,
          ),
          borderColor: held ? tokens.accent : edgeOf(context, color),
          borderWidth: held ? 2 : max(1, tokens.borderWidth),
          dashed: held || review,
          radius: radius,
          child: LayoutBuilder(
            builder: (context, box) {
              final line = (MediaQuery.textScalerOf(context).scale(11.5) * 1.2)
                  .ceilToDouble();
              // Narrow columns need their width for the words.
              final beside = box.maxWidth < 110 ? 4.0 : 9.0;
              final above = box.maxHeight < line * 3 ? 3.0 : 6.0;
              // A little less than a line may be missing to rounding.
              final lines = max(
                1,
                ((box.maxHeight - 2 * above + 1) / line).floor(),
              );
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: beside,
                  vertical: above,
                ),
                child: OpensInFull(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: Text(
                          blockName(block),
                          maxLines: max(1, lines - 1),
                          overflow: TextOverflow.ellipsis,
                          style: name,
                        ),
                      ),
                      if (lines > 1)
                        Text(
                          time,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: name.copyWith(fontWeight: FontWeight.w400),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
