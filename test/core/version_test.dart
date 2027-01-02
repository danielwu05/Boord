import 'dart:io';

import 'package:borrd/core/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the version is the one of pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('version:'));
    expect(line.split(':').last.trim().split('+').first, appVersion);
  });

  test('versions are compared by number', () {
    expect(isNewer('1.10.0', than: '1.9.9'), isTrue);
    expect(isNewer('v2.0.0', than: '1.9.9'), isTrue);
    expect(isNewer('1.0.1', than: '1.0.0'), isTrue);
    expect(isNewer('1.0.0', than: '1.0.0'), isFalse);
    expect(isNewer('0.9.9', than: '1.0.0'), isFalse);
    for (final odd in ['', 'v2', '2.0.0-beta', '2.0.0.1', 'latest']) {
      expect(isNewer(odd, than: '1.0.0'), isFalse, reason: odd);
    }
  });
}
