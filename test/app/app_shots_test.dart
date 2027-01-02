// Draws every page of the app, inside the shell, to look at:
//
//     SHOTS=1 flutter test test/app/app_shots_test.dart
//
// The pictures go to build/shots/app. SHOT_PAGES=today,stats draws only those,
// and SHOT_DARK, SHOT_TEXT=1.6 and SHOT_STYLE=brutalist change the look.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/filled_store.dart';
import '../helpers/pump.dart';
import '../shell/shell_helpers.dart' show containerOf;

void main() {
  final env = Platform.environment;
  final only = env['SHOT_PAGES']?.split(',');
  final dark = env.containsKey('SHOT_DARK');
  final scale = double.parse(env['SHOT_TEXT'] ?? '1');
  final style = StyleId.values.byName(env['SHOT_STYLE'] ?? 'classic');
  final pages = [
    for (final module in registry)
      for (final page in module.pages)
        if (only == null || only.contains(page.id)) page.id,
  ];
  for (final size in const [
    Size(390, 1900),
    Size(820, 1700),
    Size(1366, 1300),
  ]) {
    testWidgets(
      'pages at ${size.width.toInt()}',
      skip: !env.containsKey('SHOTS'),
      (tester) async {
        final clock = FakeClock(testTime);
        final store = Store.memory(clock: clock, device: 'this-device');
        addTearDown(store.close);
        fillStore(store);
        await pumpAt(
          tester,
          const Shell(),
          size: size,
          textScale: scale,
          style: style,
          brightness: dark ? Brightness.dark : Brightness.light,
          store: store,
          clock: clock,
        );
        for (final page in pages) {
          containerOf(tester).read(navProvider.notifier).go(page);
          await tester.pumpAndSettle();
          final view = tester.binding.renderViews.single;
          await tester.runAsync(() async {
            final image = await (view.debugLayer! as OffsetLayer).toImage(
              Offset.zero & view.size,
            );
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('build/shots/app/$page-${size.width.toInt()}.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
        }
      },
    );
  }
}
