import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import '../theme/borrd_theme.dart';
import '../theme/tokens.dart';

/// What everything on screen needs around it: the style, the text size and the
/// background. The app and the tests share it.
class AppFrame extends StatelessWidget {
  const AppFrame({
    super.key,
    required this.tokens,
    this.textSize = 1,
    required this.child,
  });

  final StyleTokens tokens;

  /// Multiplies the system's own text size.
  final double textSize;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dark = tokens.background.computeLuminance() < 0.5;
    final icons = dark ? Brightness.light : Brightness.dark;
    return MediaQuery(
      data: media.copyWith(
        textScaler: MultipliedScaler(media.textScaler, textSize),
      ),
      child: BorrdTheme(
        tokens: tokens,
        child: Theme(
          data: _materialTheme(tokens, dark),
          child: AnnotatedRegion(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              statusBarIconBrightness: icons,
              systemNavigationBarIconBrightness: icons,
              statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            ),
            child: ColoredBox(
              color: tokens.background,
              child: Builder(
                builder: (context) =>
                    DefaultTextStyle(style: body(context), child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// For the few Material parts in use, such as text selection.
ThemeData _materialTheme(StyleTokens tokens, bool dark) {
  final scheme = dark ? const ColorScheme.dark() : const ColorScheme.light();
  return ThemeData(
    colorScheme: scheme.copyWith(
      primary: tokens.accent,
      onPrimary: tokens.onAccent,
      surface: tokens.card,
      onSurface: tokens.ink,
    ),
    fontFamily: tokens.bodyFont,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: tokens.accent,
      selectionHandleColor: tokens.accent,
      selectionColor: tokens.accent.withValues(alpha: 0.3),
    ),
  );
}

class MultipliedScaler extends TextScaler {
  const MultipliedScaler(this.system, this.factor);

  final TextScaler system;
  final double factor;

  // The system enlarges small text more than large text, so it goes first.
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is MultipliedScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}
