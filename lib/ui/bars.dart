import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'numbers.dart';

/// Amounts side by side, such as one for each of the next days. One of them is
/// picked, and [describe] says below the bars what it is. Tap or drag along the
/// bars to pick another.
class Bars extends StatefulWidget {
  const Bars({
    super.key,
    required this.values,
    required this.describe,
    required this.label,
    required this.ends,
    this.start = 0,
    this.unit = '',
    this.height = 96,
  });

  final List<int> values;

  /// What the bar at a place stands for, in words: `Mon 4 Jan: 12 reviews`.
  final String Function(int index) describe;

  /// What the whole chart shows, for screen readers.
  final String label;

  /// Below the first and the last bar.
  final (String, String) ends;

  /// The one picked at first.
  final int start;

  /// After the highest amount, such as `%`.
  final String unit;
  final double height;

  @override
  State<Bars> createState() => _BarsState();
}

class _BarsState extends State<Bars> {
  late int _picked = widget.start;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final values = widget.values;
    if (values.isEmpty) return const SizedBox();
    final picked = _picked.clamp(0, values.length - 1);
    final most = values.reduce(max);
    final quiet = body(context, size: 12.8, color: tokens.mute);
    void pick(int index) =>
        setState(() => _picked = index.clamp(0, values.length - 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text('most ${full(most)}${widget.unit}', style: quiet),
        Semantics(
          container: true,
          label: widget.label,
          value: widget.describe(picked),
          increasedValue: widget.describe(min(picked + 1, values.length - 1)),
          decreasedValue: widget.describe(max(picked - 1, 0)),
          onIncrease: () => pick(picked + 1),
          onDecrease: () => pick(picked - 1),
          child: LayoutBuilder(
            builder: (context, box) {
              void at(Offset place) =>
                  pick((place.dx / box.maxWidth * values.length).floor());
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                excludeFromSemantics: true,
                onTapDown: (details) => at(details.localPosition),
                onHorizontalDragUpdate: (details) => at(details.localPosition),
                child: CustomPaint(
                  size: Size(box.maxWidth, widget.height),
                  painter: _BarsPainter(
                    values,
                    picked,
                    color: tokens.ink,
                    pickedColor: tokens.accent,
                    line: tokens.line,
                    radius: tokens.r1 == 0 ? 0 : 3,
                  ),
                ),
              );
            },
          ),
        ),
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 8,
            children: [
              Flexible(child: Text(widget.ends.$1, style: quiet)),
              Flexible(child: Text(widget.ends.$2, style: quiet)),
            ],
          ),
        ),
        ExcludeSemantics(
          child: Text(
            widget.describe(picked),
            style: body(context, size: 14.4, weight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter(
    this.values,
    this.picked, {
    required this.color,
    required this.pickedColor,
    required this.line,
    required this.radius,
  });

  final List<int> values;
  final int picked;
  final Color color, pickedColor, line;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final most = max(1, values.reduce(max));
    final step = size.width / values.length;
    final gap = min(2.0, step * 0.25);
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, size.width, 1),
      Paint()..color = line,
    );
    for (final (i, value) in values.indexed) {
      final full = Rect.fromLTWH(
        i * step + gap / 2,
        0,
        step - gap,
        size.height,
      );
      if (i == picked) {
        canvas.drawRect(
          full,
          Paint()..color = pickedColor.withValues(alpha: 0.12),
        );
      }
      if (value <= 0) continue;
      // Any amount shows at least a little.
      final height = max(2.0, (size.height - 1) * value / most);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(full.left, size.height - height, full.width, height),
          topLeft: Radius.circular(min(radius, height)),
          topRight: Radius.circular(min(radius, height)),
        ),
        Paint()..color = i == picked ? pickedColor : color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}

/// A line with a name, a bar and a percentage. [mark] is a place on the bar to
/// compare with, from 0 to 1.
class BarRow extends StatelessWidget {
  const BarRow({
    super.key,
    required this.text,
    required this.value,
    this.mark,
    this.note,
  });

  final String text;

  /// From 0 to 1.
  final double value;
  final double? mark;

  /// More about it, after the percentage.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final percent = '${(value * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Semantics(
        container: true,
        label: [text, percent, ?note].join(', '),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 10,
              children: [
                Expanded(child: Text(text, style: body(context))),
                Text(
                  [percent, ?note].join(' · '),
                  style: body(context, size: 14.4, color: tokens.mute),
                ),
              ],
            ),
            SizedBox(
              height: 12,
              child: CustomPaint(
                painter: _RowPainter(
                  value.clamp(0, 1),
                  mark,
                  color: tokens.ink,
                  track: tokens.fill2,
                  markColor: tokens.accent,
                  radius: tokens.r1 == 0 ? 0 : 4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowPainter extends CustomPainter {
  const _RowPainter(
    this.value,
    this.mark, {
    required this.color,
    required this.track,
    required this.markColor,
    required this.radius,
  });

  final double value, radius;
  final double? mark;
  final Color color, track, markColor;

  @override
  void paint(Canvas canvas, Size size) {
    RRect bar(double width) => RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 2, width, size.height - 4),
      Radius.circular(radius),
    );
    canvas.drawRRect(bar(size.width), Paint()..color = track);
    if (value > 0) {
      canvas.drawRRect(bar(size.width * value), Paint()..color = color);
    }
    if (mark case final mark?) {
      canvas.drawRect(
        Rect.fromLTWH(
          (size.width * mark).clamp(0, size.width - 3),
          0,
          3,
          size.height,
        ),
        Paint()..color = markColor,
      );
    }
  }

  @override
  bool shouldRepaint(_RowPainter old) => true;
}
