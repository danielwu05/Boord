import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/sidebar.dart';
import 'package:borrd/shell/tabs_bar.dart';
import 'package:borrd/shell/undo.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

void main() {
  late Store store;

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
  });

  /// The part of the window that has the focus.
  String part() {
    final context = primaryFocus!.context!;
    if (context.findAncestorWidgetOfExactType<Sidebar>() != null) {
      return 'sidebar';
    }
    if (context.findAncestorWidgetOfExactType<TabsBar>() != null) return 'tabs';
    if (context.findAncestorWidgetOfExactType<UndoHost>() != null) {
      return 'undo';
    }
    if (context.findAncestorWidgetOfExactType<PageHost>() != null) {
      return 'page';
    }
    return 'buttons';
  }

  /// The parts in the order Tab reaches them, each as often as it is entered.
  Future<List<String>> parts(
    WidgetTester tester, {
    bool backwards = false,
  }) async {
    final seen = <FocusNode>{};
    final order = <String>[];
    while (true) {
      if (backwards) {
        await pressWith(
          tester,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.tab,
        );
      } else {
        await press(tester, LogicalKeyboardKey.tab);
      }
      if (!seen.add(primaryFocus!)) return order;
      if (order.lastOrNull != part()) order.add(part());
    }
  }

  for (final (size, expected) in [
    (desktop, ['sidebar', 'page', 'undo', 'buttons']),
    (phone, ['page', 'undo', 'buttons', 'tabs']),
  ]) {
    for (final page in ['today', 'calendar']) {
      testWidgets('Tab goes through $page part by part at ${size.width}', (
        tester,
      ) async {
        await pumpAt(
          tester,
          const Shell(),
          size: size,
          store: store,
          overrides: [modulesProvider.overrideWithValue(testModules)],
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Shell));
        goTo(context, page);
        await tester.pumpAndSettle();
        showUndo(context, 'Deleted', () {});
        await tester.pump();
        expect(await parts(tester), expected);
        primaryFocus!.unfocus();
        await tester.pump();
        expect(await parts(tester, backwards: true), expected.reversed);
      });
    }
  }
}
