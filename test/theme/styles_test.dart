import 'dart:math';

import 'package:borrd/theme/styles.dart';
import 'package:borrd/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

StyleTokens light(
  StyleId id, {
  Color? accent,
  String? font,
  double corners = 1,
}) => resolveStyle(
  id: id,
  brightness: Brightness.light,
  accent: accent,
  font: font,
  corners: corners,
);

void main() {
  test('styles are listed in picker order', () {
    expect(StyleId.values.map((s) => s.name), [
      'classic',
      'minimal',
      'highContrast',
      'ios',
      'tech',
      'aurora',
      'terracotta',
      'brutalist',
      'rosewood',
    ]);
  });

  for (final id in StyleId.values) {
    for (final brightness in Brightness.values) {
      test('${id.name} ${brightness.name} has readable ink', () {
        final t = resolveStyle(id: id, brightness: brightness);
        final minimum = id == StyleId.highContrast ? 7.0 : 4.5;
        expect(contrast(t.ink, t.card), greaterThanOrEqualTo(minimum));
        expect(contrast(t.ink, t.background), greaterThanOrEqualTo(minimum));
      });
    }
  }

  test('Classic light matches the wireframe', () {
    final t = light(StyleId.classic);
    expect(t.card, const Color(0xffffffff));
    expect(t.background, const Color(0xffffffff));
    expect(t.side, const Color(0xfff2f4f8));
    expect(t.fill, const Color(0xfff2f4f8));
    expect(t.line, const Color(0xffc9d0de));
    expect(t.ink, const Color(0xff0b1f4b));
    expect(t.mute, const Color(0xff5b6782));
    expect(t.accent, const Color(0xffe0115f));
    expect(t.onAccent, const Color(0xffffffff));
    expect(t.accent2, const Color(0xff0b1f4b));
    expect(t.bodyFont, 'Red Hat Text');
    expect(t.displayFont, 'Red Hat Display');
    expect([t.r1, t.r2, t.r3], [5, 10, 14]);
    expect(t.borderWidth, 1.5);
    expect(t.shadow, ShadowKind.none);
    expect(t.pillTags, isTrue);
  });

  test('dark brightness uses the dark palette', () {
    final t = resolveStyle(id: StyleId.classic, brightness: Brightness.dark);
    expect(t.card, const Color(0xff0f1a38));
    expect(t.ink, const Color(0xffe8ecf6));
  });

  test('untouched Classic uses the wireframe\'s hand-picked shades', () {
    final day = light(StyleId.classic);
    expect(day.fill2, const Color(0xffe3e7ef));
    expect(day.accentSoft, const Color(0xfffde6ef));
    final night = resolveStyle(
      id: StyleId.classic,
      brightness: Brightness.dark,
    );
    expect(night.fill2, const Color(0xff1e2b57));
    expect(night.accentSoft, const Color(0xff3a1030));
  });

  test('customised Classic mixes its shades like every other style', () {
    for (final t in [
      // The style's own pink, chosen by hand, still counts as custom.
      light(StyleId.classic, accent: const Color(0xffe0115f)),
      light(StyleId.classic, font: 'Inter'),
      light(StyleId.classic, corners: 1.6),
      light(StyleId.minimal),
    ]) {
      expect(t.fill2, Color.lerp(t.fill, t.line, 0.55));
      expect(t.accentSoft, Color.lerp(t.card, t.accent, 0.16));
    }
  });

  test('Brutalist is square, with square tags and a hard shadow', () {
    final t = light(StyleId.brutalist);
    expect([t.r1, t.r2, t.r3], [0, 0, 0]);
    expect(t.pillTags, isFalse);
    expect(t.shadow, ShadowKind.hard);
  });

  test('corners scale the radii', () {
    expect(light(StyleId.classic, corners: 1.6).r3, 22.4);
    final square = light(StyleId.classic, corners: 0);
    expect([square.r1, square.r2, square.r3], [0, 0, 0]);
    expect(square.pillTags, isFalse);
  });

  test('a custom accent picks black or white text by luminance', () {
    final yellow = light(StyleId.classic, accent: const Color(0xffffff00));
    expect(yellow.accent, const Color(0xffffff00));
    expect(yellow.onAccent, const Color(0xff000000));
    expect(yellow.accentSoft, Color.lerp(yellow.card, yellow.accent, 0.16));
    final violet = light(StyleId.classic, accent: const Color(0xff6d28d9));
    expect(violet.onAccent, const Color(0xffffffff));
  });

  test('without a custom accent the style keeps its own onAccent', () {
    expect(light(StyleId.brutalist).onAccent, const Color(0xff09090b));
  });

  test('a custom font replaces both fonts', () {
    final t = light(StyleId.rosewood, font: 'Fredoka');
    expect([t.bodyFont, t.displayFont], ['Fredoka', 'Fredoka']);
  });

  test('tokens with the same values are equal', () {
    expect(light(StyleId.ios), light(StyleId.ios));
    expect(light(StyleId.ios).hashCode, light(StyleId.ios).hashCode);
  });

  test('tokens that differ in anything are not equal', () {
    final base = light(StyleId.classic);
    for (final other in [
      light(StyleId.minimal),
      light(StyleId.classic, accent: const Color(0xffffff00)),
      light(StyleId.classic, font: 'Inter'),
      light(StyleId.classic, corners: 0.6),
      resolveStyle(id: StyleId.classic, brightness: Brightness.dark),
    ]) {
      expect(other, isNot(base));
    }
  });
}
