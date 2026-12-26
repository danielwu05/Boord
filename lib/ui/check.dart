import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'list_row.dart';
import 'pressable.dart';
import 'side_row.dart';

/// A checkbox. [label] is what screen readers say.
class CheckBox extends StatelessWidget {
  const CheckBox({
    super.key,
    required this.value,
    required this.label,
    this.onChanged,
    this.alignment = Alignment.center,
  });

  final bool value;
  final String label;

  /// Where the box sits in its touch target.
  final Alignment alignment;

  /// Null disables the checkbox.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onChanged == null ? null : () => onChanged!(!value),
    label: label,
    checked: value,
    radius: BorrdTheme.of(context).r2,
    builder: (_, active) => _Mark(
      value: value,
      active: active,
      enabled: onChanged != null,
      alignment: alignment,
    ),
  );
}

/// A checkbox with its text, and a line above it like a [ListRow]. A tap anywhere on the text checks it, unless
/// [onTap] is given: that opens the item, and only the box checks it.
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.value,
    required this.text,
    this.sub,
    this.trailing,
    this.onChanged,
    this.onTap,
    this.strike = false,
  });

  final bool value;
  final String text;
  final String? sub;
  final Widget? trailing;

  /// Null disables the checkbox.
  final ValueChanged<bool>? onChanged;

  final VoidCallback? onTap;

  /// Crosses the text out while it is checked.
  final bool strike;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final done = strike && value;
    final label = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: body(
              context,
              color: done ? tokens.mute : tokens.ink,
            ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
          ),
          if (sub != null)
            Text(sub!, style: body(context, size: 13.6, color: tokens.mute)),
        ],
      ),
    );
    final toggle = onChanged == null ? null : () => onChanged!(!value);
    // The box alone is 36 px wide, or more with large text.
    final box = max(36.0, _boxSize(context) + 8);
    return RowLine(
      color: tokens.line,
      child: SideRow(
        runEnd: 8,
        minMain: box + minRowText(context),
        main: onTap == null
            ? Pressable(
                onTap: toggle,
                checked: value,
                radius: tokens.r1,
                builder: (_, active) => SideRow(
                  gap: 0,
                  minMain: 0,
                  leading: SizedBox(
                    width: box,
                    child: _Mark(
                      value: value,
                      active: active,
                      enabled: toggle != null,
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  main: label,
                ),
              )
            : SideRow(
                gap: 0,
                minMain: 0,
                leading: SizedBox(
                  width: box,
                  child: CheckBox(
                    value: value,
                    label: text,
                    onChanged: onChanged,
                    alignment: Alignment.centerLeft,
                  ),
                ),
                main: Pressable(
                  onTap: onTap,
                  radius: tokens.r1,
                  builder: (_, _) => label,
                ),
              ),
        trailing: quietSide(context, trailing),
      ),
    );
  }
}

double _boxSize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(20);

class _Mark extends StatelessWidget {
  const _Mark({
    required this.value,
    required this.active,
    required this.enabled,
    required this.alignment,
  });

  final bool value, active, enabled;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Align(
      alignment: alignment,
      widthFactor: 1,
      heightFactor: 1,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: DecoratedBox(
          key: const Key('mark'),
          decoration: BoxDecoration(
            color: value ? tokens.ink : (active ? tokens.fill2 : null),
            border: Border.all(color: tokens.ink, width: 2),
            borderRadius: BorderRadius.circular(tokens.r1),
          ),
          child: CustomPaint(
            size: Size.square(_boxSize(context)),
            painter: value ? _TickPainter(tokens.card) : null,
          ),
        ),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.drawPath(
      Path()
        ..moveTo(s * 0.27, s * 0.52)
        ..lineTo(s * 0.44, s * 0.68)
        ..lineTo(s * 0.74, s * 0.34),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.11
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => color != old.color;
}
