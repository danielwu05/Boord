import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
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
        borderColor: dot ?? color,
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

/// A coloured dot, such as a tag's colour.
class Dot extends StatelessWidget {
  const Dot({super.key, required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

/// An event in a calendar. [review] marks a review borrd planned by itself.
class EventChip extends StatelessWidget {
  const EventChip({
    super.key,
    required this.text,
    this.tags,
    this.review = false,
    this.onTap,
  });

  final String text;

  /// Shown after the text of one that can be tapped.
  final Widget? tags;
  final bool review;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final color = review ? tokens.accent : tokens.ink;
    final style = body(context, size: 12.8, color: color);
    Widget frame(Widget text, {bool active = false}) => Framed(
      color: active ? tokens.fill2 : null,
      borderColor: color,
      borderWidth: max(1, tokens.borderWidth),
      dashed: review,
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
