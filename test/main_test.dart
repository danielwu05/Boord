import 'package:borrd/main.dart';
import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('shows the logo and wordmark in ${brightness.name} Classic', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(const BorrdApp());

      expect(find.byType(BorrdLogo), findsOneWidget);
      expect(find.text('borrd'), findsOneWidget);
      final context = tester.element(find.byType(BorrdLogo));
      final expected = resolveStyle(
        id: StyleId.classic,
        brightness: brightness,
      );
      expect(BorrdTheme.of(context).ink, expected.ink);
      expect(
        tester.widget<ColoredBox>(find.byKey(const Key('page'))).color,
        expected.background,
      );
    });
  }
}
