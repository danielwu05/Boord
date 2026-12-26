import 'dart:ui';

enum ShadowKind { none, soft, hard }

/// Every colour, font and measure a screen may use.
class StyleTokens {
  const StyleTokens({
    required this.card,
    required this.background,
    required this.side,
    required this.fill,
    required this.fill2,
    required this.line,
    required this.ink,
    required this.mute,
    required this.accent,
    required this.onAccent,
    required this.accent2,
    required this.accentSoft,
    required this.bodyFont,
    required this.displayFont,
    required this.r1,
    required this.r2,
    required this.r3,
    required this.borderWidth,
    required this.shadow,
    required this.pillTags,
  });

  final Color card, background, side, fill, fill2, line, ink, mute;
  final Color accent, onAccent, accent2, accentSoft;
  final String bodyFont, displayFont;
  final double r1, r2, r3, borderWidth;
  final ShadowKind shadow;
  final bool pillTags;

  Object get _values => (
    card,
    background,
    side,
    fill,
    fill2,
    line,
    ink,
    mute,
    accent,
    onAccent,
    accent2,
    accentSoft,
    bodyFont,
    displayFont,
    r1,
    r2,
    r3,
    borderWidth,
    shadow,
    pillTags,
  );

  @override
  bool operator ==(Object other) =>
      other is StyleTokens && other._values == _values;

  @override
  int get hashCode => _values.hashCode;
}
