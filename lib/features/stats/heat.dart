import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import 'coming_reviews.dart';

/// A square for each day of the last half year, darker with more reviews. Each
/// column is a week, which starts as in the settings. Tap a day to read it.
class Heat extends ConsumerStatefulWidget {
  const Heat(this.perDay, {super.key});

  final Map<Day, int> perDay;

  @override
  ConsumerState<Heat> createState() => _HeatState();
}

class _HeatState extends ConsumerState<Heat> {
  static const _weeks = 26;

  Day? _picked;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final today = ref.watch(todayProvider);
    final (order, start) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.weekStart.weekday)),
    );
    final thisWeek = today.addDays(-((today.weekday - start + 7) % 7));
    final first = thisWeek.addDays(-7 * (_weeks - 1));
    final days = today.diff(first) + 1;
    final counts = [
      for (var i = 0; i < days; i++) widget.perDay[first.addDays(i)] ?? 0,
    ];
    final picked = (_picked ?? today).diff(first).clamp(0, days - 1);
    String describe(int i) {
      final day = first.addDays(i);
      return '${i == days - 1 ? 'Today' : formatShortDay(day, order)}: '
          '${countReviews(counts[i])}';
    }

    void pick(int i) =>
        setState(() => _picked = first.addDays(i.clamp(0, days - 1)));
    final quiet = body(context, size: 12.8, color: tokens.mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Semantics(
          container: true,
          label: 'Reviews per day in the last six months',
          value: describe(picked),
          increasedValue: describe((picked + 1).clamp(0, days - 1)),
          decreasedValue: describe((picked - 1).clamp(0, days - 1)),
          onIncrease: () => pick(picked + 1),
          onDecrease: () => pick(picked - 1),
          child: LayoutBuilder(
            builder: (context, box) {
              final step = (box.maxWidth / _weeks).clamp(0.0, 22.0);
              return Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    final at = details.localPosition;
                    pick(
                      (at.dx / step).floor().clamp(0, _weeks - 1) * 7 +
                          (at.dy / step).floor().clamp(0, 6),
                    );
                  },
                  child: CustomPaint(
                    size: Size(step * _weeks, step * 7),
                    painter: _HeatPainter(
                      counts,
                      picked,
                      ink: tokens.ink,
                      empty: tokens.fill2,
                      edge: Color.lerp(tokens.line, tokens.mute, 0.5)!,
                      accent: tokens.accent,
                      radius: tokens.r1 == 0 ? 0 : 3,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        ExcludeSemantics(
          child: Text(
            describe(picked),
            style: body(context, size: 14.4, weight: FontWeight.w700),
          ),
        ),
        Text(
          'The stronger the square, the more reviews that day.',
          style: quiet,
        ),
      ],
    );
  }
}

class _HeatPainter extends CustomPainter {
  const _HeatPainter(
    this.counts,
    this.picked, {
    required this.ink,
    required this.empty,
    required this.edge,
    required this.accent,
    required this.radius,
  });

  final List<int> counts;
  final int picked;
  final Color ink, empty, edge, accent;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.height / 7;
    final most = counts.fold(1, (a, b) => a > b ? a : b);
    for (final (i, count) in counts.indexed) {
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          (i ~/ 7) * step + 1,
          (i % 7) * step + 1,
          step - 2,
          step - 2,
        ),
        Radius.circular(radius),
      );
      // Four steps are easier to tell apart than a smooth scale.
      final level = count == 0 ? 0 : (count * 4 / most).ceil();
      canvas.drawRRect(
        box,
        Paint()
          ..color = level == 0
              ? empty
              : Color.lerp(empty, ink, 0.25 + level * 0.1875)!,
      );
      // A day without reviews has an outline, so that it can be seen.
      if (level == 0 && i != picked) {
        canvas.drawRRect(
          box.deflate(0.5),
          Paint()
            ..color = edge
            ..style = PaintingStyle.stroke,
        );
      }
      if (i == picked) {
        canvas.drawRRect(
          box,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter old) => true;
}
