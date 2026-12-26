import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'framed.dart';
import 'pressable.dart';

/// A button. [primary] is for the one main action of a page or dialog.
/// Without [onPressed] it is disabled.
class Btn extends StatelessWidget {
  const Btn(
    this.label, {
    super.key,
    this.onPressed,
    this.primary = false,
    this.small = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary, small;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => _Button(
    onPressed: onPressed,
    primary: primary,
    minSize: small ? 36 : 44,
    padding: EdgeInsets.symmetric(horizontal: small ? 10 : 14, vertical: 4),
    size: small ? 13.6 : 16,
    builder: (style) => Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 6,
      children: [
        if (icon != null)
          Icon(
            icon,
            size: style.fontSize! * 1.2,
            color: style.color,
            applyTextScaling: true,
          ),
        Flexible(
          child: Text(label, style: style, textAlign: TextAlign.center),
        ),
      ],
    ),
  );
}

/// A square button with only an icon. [label] is what screen readers say.
class IconBtn extends StatelessWidget {
  const IconBtn(
    this.icon, {
    super.key,
    required this.label,
    this.onPressed,
    this.primary = false,
    this.small = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary, small;

  @override
  Widget build(BuildContext context) => _Button(
    onPressed: onPressed,
    primary: primary,
    label: label,
    minSize: small ? 36 : 44,
    padding: const EdgeInsets.all(4),
    size: small ? 18 : 22,
    builder: (style) => Icon(
      icon,
      size: style.fontSize,
      color: style.color,
      applyTextScaling: true,
    ),
  );
}

class _Button extends StatelessWidget {
  const _Button({
    required this.onPressed,
    required this.primary,
    required this.minSize,
    required this.padding,
    required this.size,
    required this.builder,
    this.label,
  });

  final VoidCallback? onPressed;
  final bool primary;
  final double minSize, size;
  final EdgeInsets padding;
  final Widget Function(TextStyle style) builder;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: onPressed,
      label: label,
      minSize: minSize,
      radius: tokens.r2,
      builder: (context, active) => Opacity(
        opacity: onPressed == null ? 0.4 : 1,
        child: Framed(
          color: primary
              ? (active
                    ? Color.lerp(tokens.accent, tokens.ink, 0.15)
                    : tokens.accent)
              : (active ? tokens.fill2 : tokens.card),
          borderColor: primary ? tokens.accent : tokens.ink,
          borderWidth: max(1, tokens.borderWidth),
          radius: tokens.r2,
          padding: padding,
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: builder(
              body(
                context,
                size: size,
                weight: FontWeight.w500,
                color: primary ? tokens.onAccent : tokens.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
