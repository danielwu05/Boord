import 'package:borrd/features/settings/autostart_row.dart';
import 'package:borrd/platform/autostart.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

void main() {
  final row = find.text('Open borrd when the computer starts');

  Future<void> show(WidgetTester tester, Autostart autostart) => pumpAt(
    tester,
    const AutostartRow(),
    overrides: [autostartProvider.overrideWithValue(autostart)],
  );
  bool isOn(WidgetTester tester) =>
      tester.widget<CheckRow>(find.byType(CheckRow)).value;

  testWidgets('turns it on and off', (tester) async {
    final autostart = FakeAutostart();
    await show(tester, autostart);
    expect(isOn(tester), isFalse);
    await tester.tap(row);
    await tester.pump();
    expect(autostart.isOn, isTrue);
    expect(isOn(tester), isTrue);
    await tester.tap(row);
    await tester.pump();
    expect(autostart.isOn, isFalse);
  });

  testWidgets('says why it did not work, and stays as it was', (tester) async {
    await show(tester, FakeAutostart(fails: true));
    await tester.tap(row);
    await tester.pump();
    expect(isOn(tester), isFalse);
    expect(find.textContaining('could not be changed'), findsOneWidget);
  });

  testWidgets('is not there on phones', (tester) async {
    await show(tester, const NoAutostart());
    expect(row, findsNothing);
  });
}
