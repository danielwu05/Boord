import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/settings/settings_page.dart';
import 'package:borrd/features/today/today_module.dart';
import 'package:borrd/shell/block_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../settings/pump_app.dart';

/// Today as the shell shows it, arranged from the settings.
void main() {
  testWidgets('the planning style decides what Today shows', (tester) async {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    const module = TodayModule();
    final modules = [
      module,
      FakeModule(
        pages: [fakePage('settings', 'Settings')],
        todayBlocks: [fakeBlock('agenda'), fakeBlock('gym')],
      ),
    ];
    Future<void> show(Widget child) async {
      await pumpWith(
        tester,
        child,
        store: store,
        clock: clock,
        modules: modules,
        size: phone,
      );
      await tester.pumpAndSettle();
    }

    Future<void> choose(String style) async {
      await show(const SettingsPage());
      await tester.ensureVisible(find.text(style));
      await tester.pumpAndSettle();
      await tester.tap(find.text(style));
      await tester.pumpAndSettle();
      await show(BlockPage(module.pages.single));
    }

    final list = find.text("Today's list"),
        timeline = find.text('block agenda');
    double top(Finder finder) => tester.getTopLeft(finder).dy;

    await show(BlockPage(module.pages.single));
    expect(find.text('Good morning'), findsOneWidget);
    expect(list, findsNothing);
    expect(timeline, findsOneWidget);
    expect(find.text('Quick access'), findsOneWidget);

    await choose('Both');
    expect(top(list), lessThan(top(timeline)));
    expect(top(timeline), lessThan(top(find.text('block gym'))));

    await choose('List');
    expect(timeline, findsNothing);
    expect(top(list), lessThan(top(find.text('block gym'))));

    await choose('Timeline');
    expect(list, findsNothing);
    expect(timeline, findsOneWidget);
  });
}
