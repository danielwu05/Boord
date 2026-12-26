import 'dart:convert';

import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

export 'overflow.dart';

const phone = Size(390, 844);
const tablet = Size(820, 1180);
const desktop = Size(1366, 768);

bool _fontsLoaded = false;

/// Loads the bundled fonts, because tests otherwise draw every glyph as a
/// square and overflow checks would measure the wrong widths.
Future<void> loadFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  await tester.runAsync(() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final entry in manifest.cast<Map<String, Object?>>()) {
      final loader = FontLoader(entry['family']! as String);
      for (final font in (entry['fonts']! as List).cast<Map>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  _fontsLoaded = true;
}

/// Shows [widget] as the whole page of a window of [size]. Each call starts
/// from fresh state.
Future<void> pumpAt(
  WidgetTester tester,
  Widget widget, {
  Size size = phone,
  double textScale = 1,
  StyleId style = StyleId.classic,
  Brightness brightness = Brightness.light,
}) async {
  await loadFonts(tester);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: BorrdTheme(
          tokens: resolveStyle(id: style, brightness: brightness),
          child: Builder(
            builder: (context) => ColoredBox(
              color: BorrdTheme.of(context).background,
              child: DefaultTextStyle(style: body(context), child: child!),
            ),
          ),
        ),
      ),
      home: Builder(
        builder: (context) =>
            DefaultTextStyle(style: body(context), child: widget),
      ),
    ),
  );
  await tester.pump();
}
