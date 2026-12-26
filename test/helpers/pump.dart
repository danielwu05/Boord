import 'dart:convert';

import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// Checks that the page made by [builder] fits at phone, tablet and desktop
/// size with text at 100% and 160%, over the whole length of its scrolling
/// areas. Fails on any layout error and on text that is cut without an
/// ellipsis. The page has to scroll by itself where it needs to.
Future<void> expectNoOverflowEverywhere(
  WidgetTester tester,
  WidgetBuilder builder,
) async {
  final problems = <String>{};
  for (final size in [phone, tablet, desktop]) {
    for (final scale in [1.0, 1.6]) {
      final at =
          '${size.width.toInt()}x${size.height.toInt()} '
          'at ${(scale * 100).round()}%';
      final previous = FlutterError.onError;
      FlutterError.onError = (details) =>
          problems.add('$at: ${details.exceptionAsString()}');
      try {
        await pumpAt(
          tester,
          Builder(builder: builder),
          size: size,
          textScale: scale,
        );
        await tester.pump(const Duration(milliseconds: 300));
        void check() =>
            problems.addAll(_cutText(tester).map((text) => '$at: $text'));
        check();
        await _scrollThrough(tester, check);
      } finally {
        FlutterError.onError = previous;
      }
    }
  }
  if (problems.isNotEmpty) fail(problems.join('\n'));
}

Iterable<String> _cutText(WidgetTester tester) sync* {
  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (!paragraph.hasSize) continue;
    final text = paragraph.textSize, box = paragraph.size;
    if (text.width > box.width + 0.5 || text.height > box.height + 0.5) {
      yield 'text $text cut to $box: "${paragraph.text.toPlainText()}"';
    }
  }
}

Future<void> _scrollThrough(WidgetTester tester, VoidCallback check) async {
  final scrollables = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .toList();
  for (final scrollable in scrollables) {
    if (!scrollable.mounted) continue;
    final position = scrollable.position;
    if (position.axis != Axis.vertical) continue;
    // A bound, so that an endless list cannot hang the test.
    for (var step = 0; step < 50; step++) {
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension).clamp(
          0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
      check();
    }
  }
}
