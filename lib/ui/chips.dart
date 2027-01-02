import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import '../theme/contrast.dart';
import 'expandable_text.dart';
import 'framed.dart';
import 'pressable.dart';

/// A small label. [accent] marks something that needs attention; [dotColor]
/// makes it a tag. A long text is cut and opens on tap, except inside a
/// tappable row: what the row opens must show it in full.
class ChipLabel extends StatelessWidget {
  const ChipLabel(this.text, {super.key, this.accent = false, this.dotColor});

  final String text;
  final bool accent;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final dot = dotColor;
    final color = accent
        ? tokens.accent
        : (dot == null ? tokens.mute : tokens.ink);
    final em = MediaQuery.textScalerOf(context).scale(12);
    final chip = ExpandableText(
      text,
      style: body(context, size: 12, color: color),
      frame: (text) => Framed(
        color: dot?.withValues(alpha: 0.14),
        borderColor: dot == null ? color : edgeOf(context, dot),
        borderWidth: 1.5,
        dashed: !accent && dot == null,
        radius: tokens.r1,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: dot == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Dot(color: dot, size: em * 0.6),
                  Flexible(child: text),
                ],
              ),
      ),
    );
    if (dot == null) return chip;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: em * 9 + 16),
      child: chip,
    );
  }
}

/// [color] for an outline, which can be seen on a card whatever colour the user
/// picked.
Color edgeOf(BuildContext context, Color color) {
  final tokens = BorrdTheme.of(context);
  return standOut(color, card: tokens.card, ink: tokens.ink);
}

/// A coloured dot, such as a tag's colour.
class Dot extends StatelessWidget {
  const Dot({super.key, required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final edge = edgeOf(context, color);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: edge == color ? null : Border.all(color: edge),
        ),
      ),
    );
  }
}

/// An event in a calendar, in the [color] of its first tag.
class EventChip extends StatelessWidget {
  const EventChip({
    super.key,
    required this.text,
    required this.color,
    this.tags,
    this.onTap,
  });

  final String text;
  final Color color;

  /// Shown after the text of one that can be tapped.
  final Widget? tags;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final style = body(context, size: 12.8);
    Widget frame(Widget text, {bool active = false}) => Framed(
      color: color.withValues(alpha: active ? 0.28 : 0.14),
      borderColor: edgeOf(context, color),
      borderWidth: max(1, tokens.borderWidth),
      radius: tokens.r2,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: text,
    );
    if (onTap == null) return ExpandableText(text, style: style, frame: frame);
    return Pressable(
      onTap: onTap,
      radius: tokens.r2,
      builder: (_, active) => frame(
        Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(text, style: style),
              ?tags,
            ],
          ),
        ),
        active: active,
      ),
    );
  }
}
