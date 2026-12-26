import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether to draw pictures to look at: `SHOTS=1 flutter test <file>`.
final drawShots = Platform.environment.containsKey('SHOTS');

/// Saves what is on screen as `build/shots/task-12/<name>.png`.
Future<void> saveShot(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.single;
  await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/task-12/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
