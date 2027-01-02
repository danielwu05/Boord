import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/filled_store.dart';
import '../helpers/pump.dart';
import '../helpers/shell.dart';

/// Pages that have no overflow test of their own, full and empty.
void main() {
  for (final page in ['exam', 'map', 'plan', 'reader', 'mail']) {
    for (final full in [true, false]) {
      testWidgets('$page fits ${full ? 'with much on it' : 'empty'}', (
        tester,
      ) async {
        final clock = FakeClock(testTime);
        final store = Store.memory(clock: clock);
        addTearDown(store.close);
        if (full) fillStore(store);
        useStore(store, clock: clock);
        await expectNoOverflowEverywhere(tester, (_) => appPage(page));
      });
    }
  }
}
