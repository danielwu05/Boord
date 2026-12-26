import 'dart:convert';

import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('text styles use the style fonts, ink and weight', (
    tester,
  ) async {
    final tokens = resolveStyle(
      id: StyleId.classic,
      brightness: Brightness.light,
    );
    late TextStyle plain, heading;
    await tester.pumpWidget(
      BorrdTheme(
        tokens: tokens,
        child: Builder(
          builder: (context) {
            expect(BorrdTheme.of(context), tokens);
            plain = body(context);
            heading = display(
              context,
              size: 30,
              weight: FontWeight.w700,
              color: tokens.accent,
            );
            return const SizedBox();
          },
        ),
      ),
    );

    expect(plain.fontFamily, 'Red Hat Text');
    expect(plain.fontSize, 16);
    expect(plain.color, tokens.ink);
    expect(plain.fontVariations, const [FontVariation('wght', 400)]);
    expect(heading.fontFamily, 'Red Hat Display');
    expect(heading.fontSize, 30);
    expect(heading.fontWeight, FontWeight.w700);
    expect(heading.color, tokens.accent);
    expect(heading.fontVariations, const [FontVariation('wght', 700)]);
  });

  testWidgets('every font a style or the font picker names is bundled', (
    tester,
  ) async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final bundled = {for (final entry in manifest) entry['family'] as String};

    expect(
      bundled,
      containsAll([
        'Red Hat Text',
        'Red Hat Display',
        'Inter',
        'Manrope',
        'Geist',
        'Nunito',
        'Space Grotesk',
        'Fredoka',
        'Sora',
        'Atkinson Hyperlegible',
        'JetBrains Mono',
        'Bodoni Moda',
      ]),
    );
  });
}
