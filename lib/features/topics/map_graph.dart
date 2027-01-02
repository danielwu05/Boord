import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'map_layout.dart';
import 'mastery.dart';

/// Below this recall, in percent, a topic is weak.
const weakRecall = 60;

/// The linked topics as boxes, with a line from each to those that build on it.
class MapGraph extends ConsumerStatefulWidget {
  const MapGraph({
    super.key,
    required this.layout,
    required this.chosen,
    required this.onChoose,
  });

  final MapLayout layout;
  final String? chosen;
  final ValueChanged<String> onChoose;

  @override
  ConsumerState<MapGraph> createState() => _MapGraphState();
}

class _MapGraphState extends ConsumerState<MapGraph> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final em = MediaQuery.textScalerOf(context).scale(16);
    final box = Size(em * 9.5, em * 5 + 18);
    final gapX = em, gapY = em * 2.4;
    final layout = widget.layout;
    final topics = ref.watch(topicsProvider);
    final needed = layout.widest * (box.width + gapX) - gapX;
    final height = layout.rows.length * (box.height + gapY) - gapY;
    return LayoutBuilder(
      builder: (context, space) {
        final width = max(needed, space.maxWidth);
        // Opens on the middle of a map that is wider than the page.
        _scroll ??= ScrollController(
          initialScrollOffset: max(0, (needed - space.maxWidth) / 2),
        );
        final places = <String, Rect>{};
        for (final (r, row) in layout.rows.indexed) {
          final used = row.length * (box.width + gapX) - gapX;
          // Short rows spread out a little where there is room.
          final extra = row.length < 2
              ? 0.0
              : min(gapX * 2, (width - used) / (row.length + 1));
          final whole = used + extra * (row.length - 1);
          for (final (i, id) in row.indexed) {
            places[id] =
                Offset(
                  (width - whole) / 2 + i * (box.width + gapX + extra),
                  r * (box.height + gapY),
                ) &
                box;
          }
        }
        return SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            height: height,
            child: CustomPaint(
              painter: _Links(
                [
                  for (final link in layout.links)
                    (
                      from: places[link.base]!.bottomCenter,
                      to: places[link.topic]!.topCenter,
                      hot:
                          link.base == widget.chosen ||
                          link.topic == widget.chosen,
                    ),
                ],
                color: tokens.mute,
                hot: tokens.ink,
              ),
              child: Stack(
                children: [
                  for (final row in layout.rows)
                    for (final id in row)
                      if (topics.byId(id) case final topic?)
                        Positioned.fromRect(
                          key: ValueKey(id),
                          rect: places[id]!,
                          child: _Box(
                            topic: topic,
                            chosen: id == widget.chosen,
                            onTap: () => widget.onChoose(id),
                          ),
                        ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Box extends ConsumerWidget {
  const _Box({required this.topic, required this.chosen, required this.onTap});

  final Topic topic;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final recall = ref.watch(masteryProvider(topic.id));
    final weak = recall != null && recall < weakRecall;
    final text = recall == null ? 'Not reviewed' : '$recall% recall';
    return Pressable(
      onTap: onTap,
      selected: chosen,
      label: '${topic.name}, $text${weak ? ', weak' : ''}',
      radius: tokens.r2,
      ringInside: true,
      builder: (context, active) => Framed(
        color: chosen || active ? tokens.fill2 : tokens.card,
        borderColor: weak ? tokens.accent : (chosen ? tokens.ink : tokens.mute),
        borderWidth: chosen || weak ? 2.5 : max(1.5, tokens.borderWidth),
        dashed: weak,
        radius: tokens.r2,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          // Together in the middle, as far from the top as from the bottom.
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              // The details beside the map have the whole name.
              child: OpensInFull(
                child: Text(
                  topic.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: body(
                    context,
                    size: 13.6,
                    weight: FontWeight.w700,
                  ).copyWith(height: 1.2),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              text,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: body(context, size: 12, color: tokens.mute),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(tokens.r1 == 0 ? 0 : 2),
              child: Container(
                height: 4,
                // Also visible on a chosen box.
                color: tokens.line,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (recall ?? 0) / 100,
                  child: ColoredBox(
                    color: weak ? tokens.accent : tokens.ink,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _Link = ({Offset from, Offset to, bool hot});

class _Links extends CustomPainter {
  const _Links(this.links, {required this.color, required this.hot});

  final List<_Link> links;
  final Color color, hot;

  @override
  void paint(Canvas canvas, Size size) {
    // The links of the chosen topic go on top.
    for (final isHot in [false, true]) {
      final paint = Paint()
        ..color = isHot ? hot : color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHot ? 2 : 1.5;
      final fill = Paint()..color = paint.color;
      for (final link in links) {
        if (link.hot != isHot) continue;
        final (a, b) = (link.from, link.to);
        final bend = max(14.0, (b.dy - a.dy).abs() * 0.45);
        canvas
          ..drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..cubicTo(
                a.dx,
                a.dy + bend,
                b.dx,
                b.dy - 6 - bend,
                b.dx,
                b.dy - 6,
              ),
            paint,
          )
          ..drawPath(
            Path()
              ..moveTo(b.dx - 4.5, b.dy - 8)
              ..lineTo(b.dx + 4.5, b.dy - 8)
              ..lineTo(b.dx, b.dy - 1)
              ..close(),
            fill,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_Links old) =>
      links != old.links || color != old.color || hot != old.hot;
}
