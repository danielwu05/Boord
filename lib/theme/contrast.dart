import 'dart:math';

import 'package:flutter/material.dart';

import 'styles.dart';

/// The contrast ratio of two opaque colours, from 1 to 21, as in WCAG.
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

/// The least contrast of large text and controls in WCAG AA.
const leastContrast = 3.0;

/// What is wrong with [accent] on [style], in the modes that [theme] can show,
/// or null when it can be read.
String? accentWarning({
  required Color accent,
  required StyleId style,
  required String styleName,
  required ThemeMode theme,
}) {
  final bad = <Brightness>[];
  for (final brightness in [
    if (theme != ThemeMode.dark) Brightness.light,
    if (theme != ThemeMode.light) Brightness.dark,
  ]) {
    final tokens = resolveStyle(id: style, brightness: brightness);
    final least = [
      tokens.card,
      tokens.background,
    ].map((surface) => contrast(accent, surface)).reduce(min);
    if (least < leastContrast) bad.add(brightness);
  }
  if (bad.isEmpty) return null;
  final where = switch (bad) {
    [Brightness.light] => 'in light mode. A darker colour works better.',
    [Brightness.dark] => 'in dark mode. A lighter colour works better.',
    _ => 'in light and dark mode. Try another colour.',
  };
  return 'This accent is hard to read with $styleName $where';
}

/// [color] when it stands out on [card], and otherwise the nearest mix of it
/// with [ink] that does. A colour the user picked can be as pale as the card.
Color standOut(Color color, {required Color card, required Color ink}) {
  for (var mix = 0.0; mix < 1; mix += 0.1) {
    final result = Color.lerp(color, ink, mix)!;
    if (contrast(result, card) >= leastContrast) return result;
  }
  return ink;
}
