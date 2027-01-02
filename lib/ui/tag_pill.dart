import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'chips.dart';
import 'framed.dart';
import 'numbers.dart';
import 'pressable.dart';

/// A tag to pick or filter by. [dashed] is for "new tag" and similar.
class TagPill extends StatelessWidget {
  const TagPill(
    this.text, {
    super.key,
    this.dotColor,
    this.count,
    this.selected = false,
    this.dashed = false,
    this.onTap,
  });

  final String text;
  final Color? dotColor;
  final int? count;
  final bool selected, dashed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final radius = tokens.pillTags ? 999.0 : 0.0;
    final em = MediaQuery.textScalerOf(context).scale(13.6);
    return Pressable(
      onTap: onTap,
      button: onTap != null,
      selected: onTap == null || dashed ? null : selected,
      minSize: 40,
      radius: radius,
      builder: (_, active) => Framed(
        color: selected
            ? tokens.ink
            : Color.alphaBlend(
                dotColor?.withValues(alpha: 0.14) ?? const Color(0x00000000),
                active ? tokens.fill2 : tokens.card,
              ),
        borderColor: selected
            ? tokens.ink
            : (dotColor == null ? tokens.line : edgeOf(context, dotColor!)),
        borderWidth: max(1, tokens.borderWidth),
        dashed: dashed,
        radius: radius,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            if (dotColor != null) Dot(color: dotColor!, size: em * 0.6),
            Flexible(
              child: Text(
                text,
                style: body(
                  context,
                  size: 13.6,
                  color: selected
                      ? tokens.card
                      : (dashed ? tokens.mute : tokens.ink),
                ),
              ),
            ),
            if (count != null)
              Text(
                fmt(count!),
                style: body(
                  context,
                  size: 11.6,
                  color: selected ? tokens.card : tokens.mute,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
