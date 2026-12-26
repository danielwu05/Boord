import 'package:borrd/core/day.dart';
import 'package:borrd/shell/day_input.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
  testWidgets('picks a day from another month, and removes it', (tester) async {
    Day? day;
    await pumpAt(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Field(
          label: 'Due',
          child: DayInput(
            value: day,
            canClear: true,
            onChanged: (value) => setState(() => day = value),
          ),
        ),
      ),
    );
    await tester.tap(find.text('No date'));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Next month'));
    await tester.pump();
    expect(find.text('January 2027'), findsOneWidget);
    await tester.tap(find.text('31'));
    await tester.pumpAndSettle();
    expect(day, Day(2027, 1, 31));
    expect(find.text('Sun 31 Jan 2027'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Remove the date'));
    await tester.pump();
    expect(day, isNull);
  });

  testWidgets('fits everywhere', (tester) async {
    await expectNoOverflowEverywhere(
      tester,
      (_) => SingleChildScrollView(
        child: Field(
          label: 'Due',
          child: DayInput(
            value: Day(2026, 9, 30),
            canClear: true,
            onChanged: (_) {},
          ),
        ),
      ),
    );
  });

  for (final size in [phone, desktop]) {
    testWidgets('the month fits at ${size.width} with large text', (
      tester,
    ) async {
      await pumpAt(
        tester,
        Builder(
          builder: (context) =>
              Btn('Open', onPressed: () => pickDay(context, title: 'Due')),
        ),
        size: size,
        textScale: 1.6,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
