import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'tags.dart';

/// Shows a colour of [tagColors] and lets the user pick another.
class ColourButton extends StatelessWidget {
  const ColourButton({
    super.key,
    required this.index,
    required this.what,
    required this.onPicked,
  });

  final int index;

  /// Whose colour it is, such as `the tag Exam`.
  final String what;
  final ValueChanged<int> onPicked;

  Future<void> _pick(BuildContext context) async {
    final picked = await showBorrdDialog<int>(
      context,
      title: 'Colour of $what',
      builder: (_) => _Colours(index),
    );
    if (picked != null && picked != index && context.mounted) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: () => _pick(context),
      label: 'Colour of $what: ${tagColorName(index)}',
      minSize: 44,
      radius: tokens.r2,
      builder: (context, active) =>
          _Swatch(colorAt(index), border: active ? tokens.ink : tokens.line),
    );
  }
}

/// The colours to choose from. Closes with the position of the one picked.
class _Colours extends StatelessWidget {
  const _Colours(this.selected);

  final int selected;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, (color, name)) in tagColors.indexed)
          if (index == selected % tagColors.length case final on)
            Pressable(
              onTap: () => Navigator.pop(context, index),
              selected: on,
              autofocus: on,
              minSize: 44,
              radius: tokens.r2,
              builder: (context, active) => Framed(
                color: active ? tokens.fill2 : null,
                borderColor: on ? tokens.ink : tokens.line,
                borderWidth: 2,
                radius: tokens.r2,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Dot(color: color, size: 22),
                    Flexible(child: Text(name, style: body(context))),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color, {required this.border});

  final Color color, border;

  @override
  Widget build(BuildContext context) => Framed(
    borderColor: border,
    borderWidth: max(1, BorrdTheme.of(context).borderWidth),
    radius: BorrdTheme.of(context).r2,
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Dot(color: color, size: 22),
    ),
  );
}
