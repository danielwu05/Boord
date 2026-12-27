import 'package:flutter/foundation.dart';

/// Whether the system may take the picture for its app switcher as soon as the
/// app is inactive, when nothing can be drawn later. On computers inactive only
/// means that another window has the focus.
bool get isPicturedWhenInactive => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};

/// Whether another window can take the focus while the app stays in view for as
/// long as the user likes.
bool get hasWindows => !isPicturedWhenInactive;
