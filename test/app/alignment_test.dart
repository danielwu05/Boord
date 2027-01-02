import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/habits/habit_grid.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/filled_store.dart';
import '../helpers/pump.dart';
import '../shell/shell_helpers.dart' show containerOf;

/// What stands below each other has to start, or end, at the same place.
void main() {
  Future<void> open(
    WidgetTester tester, {
    Size size = desktop,
    StyleId style = StyleId.classic,
  }) async {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    fillStore(store);
    await pumpAt(
      tester,
      const Shell(),
      size: Size(size.width, 2400),
      style: style,
      store: store,
      clock: clock,
    );
  }

  Future<void> go(WidgetTester tester, String page) async {
    containerOf(tester).read(navProvider.notifier).go(page);
    await tester.pumpAndSettle();
  }

  double left(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dx;

  for (final style in StyleId.values) {
    testWidgets('titles after a time start at one place in ${style.name}', (
      tester,
    ) async {
      await open(tester, style: style);
      await go(tester, 'today');
      final x = left(tester, find.text('Thermodynamics lab'));
      for (final text in ['Volunteering', 'Coffee with Ana']) {
        expect(left(tester, find.text(text)), x, reason: text);
      }
      await go(tester, 'diary');
      expect(
        left(tester, find.text('Thermodynamics lab')),
        left(tester, find.text('Coffee with Ana')),
      );
    });
  }

  for (final size in [phone, tablet, desktop]) {
    testWidgets('bars start at one place at ${size.width.toInt()}', (
      tester,
    ) async {
      await open(tester, size: size);
      for (final page in ['topics', 'cards', 'planner']) {
        await go(tester, page);
        final bars = find.byWidgetPredicate(
          (w) => w is ProgressBar && w.width == 90,
        );
        expect(bars, findsAtLeast(3));
        expect(
          {
            for (final bar in bars.evaluate())
              (bar.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
          },
          hasLength(1),
          reason: page,
        );
      }
    });

    testWidgets('search is level with the top line at ${size.width.toInt()}', (
      tester,
    ) async {
      await open(tester, size: size);
      await go(tester, 'planner');
      final search = tester.getRect(find.bySemanticsLabel('Search'));
      final beside = size == desktop
          ? tester.getRect(find.widgetWithText(Btn, 'Task'))
          : tester.getRect(find.byType(BorrdLogo));
      expect(search.center.dy, moreOrLessEquals(beside.center.dy, epsilon: 2));
      if (size != desktop) {
        final block = tester.getRect(find.byType(Block).last);
        expect(search.right, moreOrLessEquals(block.right, epsilon: 0.01));
      }
    });
  }

  testWidgets('pages begin at one height with and without buttons', (
    tester,
  ) async {
    await open(tester);
    final tops = <double>{};
    for (final page in ['planner', 'schedule', 'log', 'diary', 'gym']) {
      await go(tester, page);
      tops.add(tester.getTopLeft(find.byType(Block).first).dy);
    }
    expect(tops, hasLength(1));
  });

  testWidgets('the pencils of habits are below each other', (tester) async {
    await open(tester);
    await go(tester, 'habits');
    final pencils = find.descendant(
      of: find.byType(HabitGrid),
      matching: find.byIcon(Icons.edit_outlined),
    );
    expect(pencils, findsNWidgets(3));
    expect({
      for (var i = 0; i < 3; i++) left(tester, pencils.at(i)),
    }, hasLength(1));
  });

  testWidgets('a week of days is one line on phones', (tester) async {
    await open(tester, size: phone);
    await go(tester, 'schedule');
    expect(
      tester.getCenter(find.text('Mon')).dy,
      tester.getCenter(find.text('Sun')).dy,
    );
  });
}
