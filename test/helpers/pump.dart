import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/app_frame.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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

/// The time in tests that do not set another: a Saturday morning.
final testTime = DateTime(2026, 12, 26, 10);

Store? _store;
Clock? _clock;

/// Makes every later [pumpAt] and `expectNoOverflowEverywhere` of this test use
/// [store] and [clock], unless they are given others.
void useStore(Store store, {Clock? clock}) {
  _store = store;
  _clock = clock;
  addTearDown(() => _store = _clock = null);
}

/// Shows [widget] as the whole page of a window of [size]. Each call starts
/// from fresh state.
///
/// It reads and writes [store], which is by default an empty one in memory that
/// lasts for this call only, and takes the time from [clock], by default a
/// [FakeClock] at [testTime]. Close a store of your own with `addTearDown`.
///
/// The style comes from the arguments and not from the stored settings.
Future<void> pumpAt(
  WidgetTester tester,
  Widget widget, {
  Size size = phone,
  double textScale = 1,
  StyleId style = StyleId.classic,
  Brightness brightness = Brightness.light,
  Store? store,
  Clock? clock,
  List<Override> overrides = const [],
}) async {
  await loadFonts(tester);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final time = clock ?? _clock ?? FakeClock(testTime);
  var used = store ?? _store;
  if (used == null) {
    final own = used = Store.memory(clock: time);
    addTearDown(own.close);
  }
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        storeProvider.overrideWithValue(used),
        clockProvider.overrideWithValue(time),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => AppFrame(
          tokens: resolveStyle(id: style, brightness: brightness),
          textSize: textScale,
          child: child!,
        ),
        home: widget,
      ),
    ),
  );
  await tester.pump();
}
