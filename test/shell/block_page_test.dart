import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/block_grid.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import 'shell_helpers.dart';

void main() {
  late Store store;

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = desktop,
    double textScale = 1,
  }) => pumpAt(
    tester,
    const Shell(),
    size: size,
    store: store,
    textScale: textScale,
    overrides: [modulesProvider.overrideWithValue(testModules)],
  );

  Future<void> edit(WidgetTester tester) async {
    await tester.tap(find.text('Edit layout'));
    await tester.pumpAndSettle();
  }

  /// The blocks on screen, by row and then column.
  List<String> order(WidgetTester tester) {
    final at = <String, Offset>{};
    for (final key in ['a', 'b', 'c', 'diary', 'spare']) {
      final title = find.text('Title $key');
      if (title.evaluate().isNotEmpty) at[key] = tester.getTopLeft(title);
    }
    return at.keys.toList()..sort((x, y) {
      final dy = at[x]!.dy.compareTo(at[y]!.dy);
      return dy != 0 ? dy : at[x]!.dx.compareTo(at[y]!.dx);
    });
  }

  testWidgets('has one, two, three or four columns', (tester) async {
    for (final (size, inFirstRow) in [
      (phone, 1),
      (tablet, 2),
      (desktop, 3),
      (const Size(1800, 900), 4),
    ]) {
      await show(tester, size: size);
      final top = tester.getTopLeft(find.text('Title diary')).dy;
      final row = [
        for (final key in ['a', 'b', 'c', 'diary'])
          if (tester.getTopLeft(find.text('Title $key')).dy == top) key,
      ];
      expect(row.length, inFirstRow, reason: '$size');
    }
  });

  testWidgets('sizes, order and hidden blocks survive a restart', (
    tester,
  ) async {
    await show(tester);
    expect(order(tester), ['diary', 'a', 'b', 'c']);
    await edit(tester);
    await tapLabel(tester, 'Move Block a later');
    await tester.tap(find.text('L').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(order(tester), ['diary', 'b', 'a']);

    await show(tester);
    expect(order(tester), ['diary', 'b', 'a']);
    final first = tester.getSize(
      find.ancestor(of: find.text('Title diary'), matching: find.byType(Block)),
    );
    expect(first.width, greaterThan(900));
  });

  testWidgets('hidden blocks can be added again', (tester) async {
    await show(tester);
    await edit(tester);
    expect(find.text('Hidden blocks:'), findsOneWidget);
    await tester.tap(find.text('Hide').first);
    await tester.pumpAndSettle();
    expect(order(tester), ['a', 'b', 'c']);
    await tester.tap(find.widgetWithText(Btn, 'Block diary'));
    await tester.pumpAndSettle();
    expect(order(tester), ['a', 'b', 'c', 'diary']);

    await tester.tap(find.text('Add widget'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListRow, 'Block spare'));
    await tester.pumpAndSettle();
    expect(order(tester), ['a', 'b', 'c', 'diary', 'spare']);
    expect(
      find.text('Every block is on the page. Hide one to see it here.'),
      findsOneWidget,
    );
  });

  testWidgets('blocks keep their state while the layout is edited', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('Count 0'));
    await tester.pumpAndSettle();
    await edit(tester);
    await tapLabel(tester, 'Move Block b later');
    // Their own buttons rest meanwhile.
    await tester.tap(find.text('Count 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Count 1'), findsOneWidget);
  });

  testWidgets('Edit layout is on the right at every width', (tester) async {
    for (final size in [phone, tablet, desktop]) {
      await show(tester, size: size);
      double right(String text) =>
          tester.getTopRight(find.widgetWithText(Btn, text)).dx;
      final page = tester.getTopRight(find.byType(PageHeader)).dx;
      expect(right('Edit layout'), closeTo(page, 1), reason: '$size');
      await edit(tester);
      expect(right('Done'), closeTo(page, 1), reason: '$size');
    }
  });

  testWidgets('a layout that cannot be saved says so', (tester) async {
    await show(tester);
    await edit(tester);
    store.close();
    await tester.tap(find.text('Hide').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('layout could not be saved'), findsOneWidget);
    expect(order(tester), ['diary', 'a', 'b', 'c']);
  });

  testWidgets('dragging the dots moves a block, in one commit', (tester) async {
    await show(tester);
    await edit(tester);
    final before = store.history().length;
    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('grip diary'))),
    );
    for (final target in ['Title a', 'Title b', 'Title c']) {
      await drag.moveTo(tester.getCenter(find.text(target)));
      await tester.pump();
    }
    expect(order(tester), ['a', 'b', 'c', 'diary']);
    expect(store.history(), hasLength(before));
    await drag.up();
    await tester.pumpAndSettle();
    expect(order(tester), ['a', 'b', 'c', 'diary']);
    expect(store.history(), hasLength(before + 1));
  });

  testWidgets('blocks move up and down between rows', (tester) async {
    await show(tester);
    await edit(tester);
    double top(String key) => tester.getTopLeft(find.text('Title $key')).dy;
    // Diary, a and b are in the first row, c is below them.
    expect(top('diary'), top('a'));
    expect(top('c'), greaterThan(top('a')));
    await tapLabel(tester, 'Move Block a down');
    expect(top('a'), greaterThan(top('b')));
    await tapLabel(tester, 'Move Block a up');
    expect(top('a'), lessThan(top('c') + 1));

    // One as wide as the page, past the row below it.
    final sizes = find.descendant(
      of: find.ancestor(
        of: find.byKey(const ValueKey('grip diary')),
        matching: find.byType(Wrap),
      ),
      matching: find.text('L'),
    );
    await tester.tap(sizes.first);
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Move Block diary down');
    expect(top('diary'), greaterThan(top('b')));

    // And by dragging a small one into the empty space below everything.
    final grip = find.byKey(const ValueKey('grip b'));
    await tester.ensureVisible(grip);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(grip));
    final last = tester.getRect(find.byType(BlockGrid));
    await drag.moveTo(last.bottomCenter + const Offset(0, 6));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(order(tester).last, 'b');
    expect(top('b'), greaterThan(top('diary')));
  });

  testWidgets('dragging works by touch on a page that scrolls', (tester) async {
    await show(tester, size: const Size(390, 420));
    await tester.ensureVisible(find.text('Edit layout'));
    await edit(tester);
    final grip = find.byKey(const ValueKey('grip diary'));
    await tester.ensureVisible(grip);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(grip));
    // Held at the lower edge, the page scrolls on by itself.
    await drag.moveTo(const Offset(100, 355));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      containerOf(tester).read(pageLayoutsProvider).single.order.last,
      'diary',
    );
  });

  for (final size in [phone, tablet, desktop, const Size(1001, 700)]) {
    testWidgets('editing fits at ${size.width} with large text', (
      tester,
    ) async {
      await show(tester, size: size, textScale: 1.6);
      await tester.ensureVisible(find.text('Edit layout'));
      await edit(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
