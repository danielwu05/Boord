import 'package:borrd/data/store.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/features/stats/coming_reviews.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

void main() {
  void fill() {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    fillStore(store);
    useStore(store, clock: clock);
  }

  testWidgets('says so while there is nothing', (tester) async {
    await pumpAt(tester, appPage('stats'), size: desktop);
    expect(find.textContaining('No reviews yet.'), findsOneWidget);
    expect(find.byType(BigNumber), findsNothing);
  });

  testWidgets('fits everywhere', (tester) async {
    fill();
    await expectNoOverflowEverywhere(tester, (_) => appPage('stats'));
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: ForecastBlock()),
    );
  });

  testWidgets('a bar says what it is when it is tapped', (tester) async {
    await pumpAt(
      tester,
      Bars(
        values: const [3, 0, 7],
        describe: (i) => 'Day $i',
        label: 'Days',
        ends: const ('a', 'b'),
      ),
    );
    expect(find.text('Day 0'), findsOneWidget);
    final bars = find.descendant(
      of: find.byType(Bars),
      matching: find.byType(GestureDetector),
    );
    await tester.tapAt(tester.getTopRight(bars) + const Offset(-5, 20));
    await tester.pump();
    expect(find.text('Day 2'), findsOneWidget);
  });
}
