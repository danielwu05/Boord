import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';

/// How much of something is done, from 0 to 1. It fills the width it gets
/// unless [width] is set; in a row, 90 is usual.
class ProgressBar extends StatelessWidget {
  const ProgressBar(
    this.value, {
    super.key,
    this.width,
    this.accent = false,
    this.label,
  });

  final double value;
  final double? width;
  final bool accent;

  /// What the bar measures, for screen readers.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    // Zero divided by zero is likely while nothing is planned yet.
    final done = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return Semantics(
      container: true,
      label: label,
      value: '${(done * 100).round()}%',
      child: SizedBox(
        width: width,
        height: 8,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(tokens.r1 == 0 ? 0 : 4),
          child: ColoredBox(
            color: tokens.fill2,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: done,
              child: ColoredBox(color: accent ? tokens.accent : tokens.ink),
            ),
          ),
        ),
      ),
    );
  }
}
