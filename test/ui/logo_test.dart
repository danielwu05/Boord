import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the logo path stays inside its view box and fills it', () {
    final bounds = logoPath().getBounds();
    const box = Rect.fromLTWH(120, 40, 1300, 1900);
    expect(box.contains(bounds.topLeft), isTrue);
    expect(box.contains(bounds.bottomRight), isTrue);
    expect(bounds.width, greaterThan(box.width * 0.9));
    expect(bounds.height, greaterThan(box.height * 0.9));
  });

  testWidgets('the logo is painted in the current ink', (tester) async {
    final tokens = resolveStyle(
      id: StyleId.classic,
      brightness: Brightness.dark,
    );
    await tester.pumpWidget(
      BorrdTheme(
        tokens: tokens,
        child: const Center(child: BorrdLogo()),
      ),
    );

    expect(tester.getSize(find.byType(BorrdLogo)), const Size(24, 35));
    expect(find.byType(CustomPaint), paints..path(color: tokens.ink));
  });
}
