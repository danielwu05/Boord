import 'package:flutter/widgets.dart';

/// The layout class of the window. It depends on the width only, never on the
/// platform.
enum ScreenSize {
  phone,
  tablet,
  desktop,
  wide;

  static ScreenSize of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);

  static ScreenSize forWidth(double width) => switch (width) {
    <= 640 => phone,
    <= 1000 => tablet,
    < 1700 => desktop,
    _ => wide,
  };

  /// Phone and tablet: columns stack and the sidebar is hidden.
  bool get isNarrow => index <= tablet.index;
}
