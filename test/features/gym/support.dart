import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

/// A Saturday, 26 December 2026.
FakeClock testClock() => FakeClock(DateTime(2026, 12, 26, 12));

/// [pumpAt] for one of this feature's pages, which the shell would scroll.
Future<void> pumpGym(
  WidgetTester tester,
  Store store,
  Clock clock,
  Widget child, {
  Size size = phone,
}) async {
  await pumpAt(tester, scrolled(child), size: size, store: store, clock: clock);
  await tester.pumpAndSettle();
}

/// The Gym page as the app shows it, where the Undo bar is.
Future<void> pumpGymPage(
  WidgetTester tester,
  Store store,
  Clock clock, {
  Size size = desktop,
}) async {
  await pumpAt(tester, appPage('gym'), size: size, store: store, clock: clock);
  await tester.pumpAndSettle();
}

Widget scrolled(Widget child) =>
    SingleChildScrollView(padding: const EdgeInsets.all(14), child: child);

/// [expectNoOverflowEverywhere] for a widget that needs the store.
Widget scoped(Store store, Clock clock, Widget child) => ProviderScope(
  overrides: [
    storeProvider.overrideWithValue(store),
    clockProvider.overrideWithValue(clock),
  ],
  child: scrolled(child),
);
