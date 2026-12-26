import 'dart:math';

import 'package:flutter/widgets.dart';

/// A box with a fill and a solid or dashed border.
class Framed extends StatelessWidget {
  const Framed({
    super.key,
    this.color,
    this.borderColor,
    this.borderWidth = 1,
    this.radius = 0,
    this.dashed = false,
    this.shadow = const [],
    this.padding = EdgeInsets.zero,
    this.child,
  });

  final Color? color, borderColor;
  final double borderWidth, radius;
  final bool dashed;
  final List<BoxShadow> shadow;
  final EdgeInsets padding;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final border = borderColor;
    return CustomPaint(
      foregroundPainter: dashed && border != null
          ? _DashedBorder(border, borderWidth, radius)
          : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadow,
          border: dashed || border == null
              ? null
              : Border.all(color: border, width: borderWidth),
        ),
        child: Padding(
          padding: padding + EdgeInsets.all(border == null ? 0 : borderWidth),
          child: child,
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color, this.width, this.radius);

  final Color color;
  final double width, radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(width / 2),
          Radius.circular(max(0, radius - width / 2)),
        ).scaleRadii(),
      );
    canvas.drawPath(_dashes(path), _stroke(color, width));
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      color != old.color || width != old.width || radius != old.radius;
}

/// A dashed horizontal line, one pixel high.
class DashedLine extends StatelessWidget {
  const DashedLine({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 1),
    painter: _DashedLinePainter(color),
  );
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height / 2)
      ..lineTo(size.width, size.height / 2);
    canvas.drawPath(_dashes(path), _stroke(color, size.height));
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => color != old.color;
}

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

/// [path] as dashes that meet evenly where the path closes.
Path _dashes(Path path) {
  const period = 7.0, dash = 4.0;
  final result = Path();
  for (final metric in path.computeMetrics()) {
    final count = max(1, (metric.length / period).round());
    final step = metric.length / count;
    for (var i = 0; i < count; i++) {
      result.addPath(
        metric.extractPath(i * step, i * step + dash * step / period),
        Offset.zero,
      );
    }
  }
  return result;
}
