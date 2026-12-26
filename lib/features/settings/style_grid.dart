import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../theme/styles.dart';
import '../../theme/tokens.dart';
import '../../ui/ui.dart';
import 'save_settings.dart';

/// The name and character of each style.
const styleNames = <StyleId, (String, String)>{
  StyleId.classic: ('Classic', 'The original navy and pink look'),
  StyleId.minimal: (
    'Minimal',
    'Stone greys and graphite, lots of space, thin borders and no visual noise',
  ),
  StyleId.highContrast: (
    'High contrast',
    'Maximum contrast (7:1 or more), strong focus and very legible type',
  ),
  StyleId.ios: (
    'iOS style',
    'Rounded groups, system blue and a crisp hierarchy',
  ),
  StyleId.tech: (
    'Tech',
    'Dense dashboard with monospaced type, cyan and terminal green',
  ),
  StyleId.aurora: (
    'Aurora',
    'Deep dark ground with a translucent violet and cyan glow',
  ),
  StyleId.terracotta: (
    'Terracotta',
    'Clay and amber on a cream ground, soft corners and quiet reading',
  ),
  StyleId.brutalist: (
    'Brutalist',
    'Bold black outlines on warm sand, hard shadows, orange and red',
  ),
  StyleId.rosewood: (
    'Rosewood',
    'Deep rose and burgundy with amber, calm corners and clean type',
  ),
};

/// The nine styles in three columns, each drawn in its own look with the
/// user's accent, font and corners, so it shows what choosing it gives.
class StyleGrid extends ConsumerWidget {
  const StyleGrid({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (theme, style, accent, font, corners) = ref.watch(
      settingsProvider.select(
        (s) => (s.theme, s.style, s.accent, s.font, s.corners),
      ),
    );
    final brightness = switch (theme) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    const columns = 3, gap = 8.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        for (var from = 0; from < StyleId.values.length; from += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                for (final id in StyleId.values.skip(from).take(columns))
                  Expanded(
                    child: _StyleTile(
                      name: styleNames[id]!.$1,
                      description: styleNames[id]!.$2,
                      tokens: resolveStyle(
                        id: id,
                        brightness: brightness,
                        accent: accent,
                        font: font,
                        corners: corners,
                      ),
                      selected: id == style,
                      onTap: () => ref.changeSettings(
                        'Changed the style to ${styleNames[id]!.$1}',
                        (s) => s.copyWith(style: id),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Text(
          styleNames[style]!.$2,
          style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
        ),
      ],
    );
  }
}

class _StyleTile extends StatelessWidget {
  const _StyleTile({
    required this.name,
    required this.description,
    required this.tokens,
    required this.selected,
    required this.onTap,
  });

  final String name, description;
  final StyleTokens tokens;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outer = BorrdTheme.of(context);
    return Pressable(
      onTap: onTap,
      label: '$name. $description',
      selected: selected,
      minSize: 44,
      radius: outer.r2,
      // The frame around the preview is in the current style, so that the
      // chosen one stands out the same way whatever it looks like.
      builder: (context, active) => Framed(
        color: active ? outer.fill2 : null,
        borderColor: selected ? outer.accent : outer.line,
        borderWidth: selected ? 3 : 1,
        radius: outer.r2,
        padding: EdgeInsets.all(selected ? 3 : 5),
        child: BorrdTheme(
          tokens: tokens,
          child: Builder(builder: _preview),
        ),
      ),
    );
  }

  Widget _preview(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tokens.background,
      borderRadius: BorderRadius.circular(tokens.r1),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      child: Framed(
        color: tokens.card,
        borderColor: tokens.line,
        borderWidth: tokens.borderWidth,
        radius: min(tokens.r3, 14),
        shadow: blockShadow(tokens),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final color in [
                  tokens.accent,
                  tokens.accent2,
                  tokens.ink,
                  tokens.fill2,
                ])
                  Dot(color: color),
              ],
            ),
            Text(
              name,
              textAlign: TextAlign.center,
              style: display(context, size: 13.6, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}
