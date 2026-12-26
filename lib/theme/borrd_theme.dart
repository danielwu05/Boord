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
///
/// The weight axis of the bundled variable fonts follows `fontWeight`, so
/// `copyWith(fontWeight:)` and the system bold-text setting both work. Don't
/// add a `wght` font variation: it would override them.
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
  color: color ?? BorrdTheme.of(context).ink,
);
