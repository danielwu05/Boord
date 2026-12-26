import 'dart:convert';
import 'dart:ui' as ui;

import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a span looks like once painted, to compare the weight actually drawn.
Future<List<int>> paintedPixels(InlineSpan span) async {
  final painter = TextPainter(text: span, textDirection: TextDirection.ltr)
    ..layout();
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Offset.zero);
  final image = await recorder.endRecording().toImage(400, 80);
  return (await image.toByteData())!.buffer.asUint8List();
}

Future<void> loadFont(String family, String file) => (FontLoader(
  family,
)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();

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
    expect(heading.fontFamily, 'Red Hat Display');
    expect(heading.fontSize, 30);
    expect(heading.fontWeight, FontWeight.w700);
    expect(heading.color, tokens.accent);
  });

  for (final (name, boldSetting, weight) in [
    ('copyWith(fontWeight:)', false, FontWeight.w700),
    ('the system bold text setting', true, null),
  ]) {
    testWidgets('$name draws body text bold', (tester) async {
      await tester.runAsync(() => loadFont('Red Hat Text', 'RedHatText'));
      final tokens = resolveStyle(
        id: StyleId.classic,
        brightness: Brightness.light,
      );
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(boldText: boldSetting),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: BorrdTheme(
              tokens: tokens,
              child: Builder(
                builder: (context) => Text(
                  'Hamburgefons',
                  style: body(context).copyWith(fontWeight: weight),
                ),
              ),
            ),
          ),
        ),
      );
      final shown = tester.widget<RichText>(find.byType(RichText)).text;

      TextSpan reference(FontWeight weight) => TextSpan(
        text: 'Hamburgefons',
        style: TextStyle(
          fontFamily: 'Red Hat Text',
          fontSize: 16,
          fontWeight: weight,
          color: tokens.ink,
        ),
      );
      await tester.runAsync(() async {
        final drawn = await paintedPixels(shown);
        expect(drawn, await paintedPixels(reference(FontWeight.w700)));
        expect(drawn, isNot(await paintedPixels(reference(FontWeight.w400))));
      });
    });
  }

  // body() and display() rely on this, so a Flutter upgrade must not lose it.
  testWidgets('fontWeight alone drives every variable font', (tester) async {
    await tester.runAsync(() async {
      for (final file in [
        'RedHatText',
        'RedHatDisplay',
        'Inter',
        'Manrope',
        'Geist',
        'Nunito',
        'SpaceGrotesk',
        'Fredoka',
        'Sora',
        'JetBrainsMono',
        'BodoniModa-Italic',
      ]) {
        await loadFont(file, file);
        for (final weight in [FontWeight.w400, FontWeight.w700]) {
          final style = TextStyle(
            fontFamily: file,
            fontSize: 32,
            fontWeight: weight,
            color: const Color(0xff000000),
          );
          final varied = style.copyWith(
            fontVariations: [FontVariation('wght', weight.value.toDouble())],
          );
          expect(
            await paintedPixels(TextSpan(text: 'Hamburg', style: style)),
            await paintedPixels(TextSpan(text: 'Hamburg', style: varied)),
            reason: '$file ${weight.value}',
          );
        }
      }
    });
  });

  testWidgets('dependants rebuild only when the tokens change', (tester) async {
    var builds = 0;
    final dependant = Builder(
      builder: (context) {
        BorrdTheme.of(context);
        builds++;
        return const SizedBox();
      },
    );
    Future<void> pump(StyleId id) => tester.pumpWidget(
      BorrdTheme(
        tokens: resolveStyle(id: id, brightness: Brightness.light),
        child: dependant,
      ),
    );

    await pump(StyleId.classic);
    await pump(StyleId.classic);
    expect(builds, 1);
    await pump(StyleId.minimal);
    expect(builds, 2);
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
