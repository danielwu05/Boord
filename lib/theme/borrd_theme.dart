import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Makes the current style's tokens available to everything below it.
class BorrdTheme extends InheritedWidget {
  const BorrdTheme({super.key, required this.tokens, required super.child});

  final StyleTokens tokens;

  static StyleTokens of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BorrdTheme>()!.tokens;

  @override
  bool updateShouldNotify(BorrdTheme oldWidget) => tokens != oldWidget.tokens;
}

/// Running text in the style's body font.
TextStyle body(
  BuildContext context, {
  double size = 16,
  FontWeight weight = FontWeight.w400,
  Color? color,
}) => _text(context, BorrdTheme.of(context).bodyFont, size, weight, color);

/// Headings and big numbers in the style's display font.
TextStyle display(
  BuildContext context, {
  double size = 16,
  FontWeight weight = FontWeight.w400,
  Color? color,
}) => _text(context, BorrdTheme.of(context).displayFont, size, weight, color);

// The bundled fonts are variable, so the weight axis has to be set too.
TextStyle _text(
  BuildContext context,
  String family,
  double size,
  FontWeight weight,
  Color? color,
) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  fontVariations: [FontVariation('wght', weight.value.toDouble())],
  color: color ?? BorrdTheme.of(context).ink,
);
