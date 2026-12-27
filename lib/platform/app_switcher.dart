import 'package:flutter/foundation.dart';

/// Whether the system may take the picture for its app switcher as soon as the
/// app is inactive, when nothing can be drawn later. On computers inactive only
/// means that another window has the focus.
bool get isPicturedWhenInactive => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};
