import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'colour_picker.dart';
import '../../theme/contrast.dart';
import 'save_settings.dart';
import 'style_grid.dart';

/// The accent: the style's own or a custom one, with a warning when a custom
/// one is hard to read.
class AccentInput extends ConsumerWidget {
  const AccentInput({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    final tokens = BorrdTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FieldCaption(
              builder: (context, caption) => Pressable(
                onTap: () => showBorrdDialog<void>(
                  context,
                  title: 'Accent colour',
                  builder: (_) => const ColourPicker(),
                ),
                label: [
                  ?caption,
                  accent == null ? "The style's colour" : hexOf(accent),
                ].join(', '),
                minSize: 44,
                radius: tokens.r2,
                builder: (context, active) => Framed(
                  color: active ? tokens.fill2 : tokens.fill,
                  borderColor: tokens.line,
                  borderWidth: max(1, tokens.borderWidth),
                  radius: tokens.r2,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Dot(color: accent ?? tokens.accent, size: 20),
                      Flexible(
                        child: Text(
                          accent == null ? 'Choose a colour' : hexOf(accent),
                          style: body(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Btn(
              "Use the style's colour",
              small: true,
              onPressed: accent == null
                  ? null
                  : () => ref.changeSettings(
                      "Changed the accent to the style's own",
                      (s) => s.copyWith(accent: null),
                    ),
            ),
          ],
        ),
        AccentWarning(accent),
      ],
    );
  }
}

/// Says when [accent] is hard to read against the current style. Null, the
/// style's own colour, never is.
class AccentWarning extends ConsumerWidget {
  const AccentWarning(this.accent, {super.key});

  final Color? accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (style, theme) = ref.watch(
      settingsProvider.select((s) => (s.style, s.theme)),
    );
    final text = accent == null
        ? null
        : accentWarning(
            accent: accent!,
            style: style,
            styleName: styleNames[style]!.$1,
            theme: theme,
          );
    if (text == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Icon(
            Icons.warning_amber_outlined,
            size: 18,
            color: BorrdTheme.of(context).ink,
            applyTextScaling: true,
          ),
          Expanded(child: Text(text, style: body(context, size: 13.6))),
        ],
      ),
    );
  }
}
