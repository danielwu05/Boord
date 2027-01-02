import 'dart:io';

import 'package:flutter/foundation.dart';

/// What to call this device until the user names it. Phones do not tell apps
/// their name.
String systemDeviceName() => switch (defaultTargetPlatform) {
  TargetPlatform.android => 'Android',
  TargetPlatform.iOS => 'iPhone or iPad',
  _ => switch (Platform.localHostname.split('.').first.trim()) {
    '' || 'localhost' => 'Computer',
    final name => name,
  },
};
