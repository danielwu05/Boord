import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/topics/map_layout.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart' show ClipRRect;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/filled_store.dart';
import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

Topic _topic(String id, [List<String> on = const []]) =>
    Topic(id: id, name: id, buildsOn: on);

void main() {
  test('every topic is below all that it builds on', () {
    final layout = MapLayout.of([
      _topic('a'),
      _topic('b', ['a']),
      _topic('c', ['a', 'b', 'deleted']),
      _topic('d', ['c', 'a']),
      _topic('alone', ['deleted']),
    ]);
    expect(layout.rows, [
      ['a'],
      ['b'],
      ['c'],
      ['d'],
    ]);
    expect(layout.links, hasLength(5));
    expect(layout.alone, ['alone']);
  });

  test('topics stand near those they are linked to', () {
    final layout = MapLayout.of([
      _topic('a'),
      _topic('b'),
      _topic('c'),
      _topic('x', ['c']),
      _topic('y', ['b']),
      _topic('z', ['a']),
    ]);
    final [bases, others] = layout.rows;
    final on = {'x': 'c', 'y': 'b', 'z': 'a'};
    expect([for (final id in others) on[id]], bases);
  });

  test('a loop from two devices does no harm', () {
    final layout = MapLayout.of([
      _topic('a', ['b', 'a']),
      _topic('b', ['a']),
    ]);
    expect(layout.rows.expand((row) => row), unorderedEquals(['a', 'b']));
  });

  Future<void> open(WidgetTester tester) async {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    fillStore(store);
    await pumpAt(
      tester,
      appPage('map'),
      size: desktop,
      store: store,
      clock: clock,
    );
  }

  testWidgets('a tap shows what a topic builds on and leads to', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Calculus II.*recall')));
    await tester.pumpAndSettle();
    final details = find.widgetWithText(Block, 'Leads to');
    for (final name in ['Linear algebra', 'Statistics']) {
      expect(
        find.descendant(of: details, matching: find.text(name)),
        findsOneWidget,
      );
    }
  });

  testWidgets('topics can be linked from here', (tester) async {
    await open(tester);
    expect(find.text('Not linked yet'), findsOneWidget);
    await tester.tap(find.text('Link topics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('French vocabulary').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Statistics').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Not linked yet'), findsNothing);
  });

  testWidgets('what a box has is in its middle', (tester) async {
    await open(tester);
    for (final name in ['Linear algebra', 'Statistics', 'Calculus II']) {
      final box = find.bySemanticsLabel(RegExp('^$name.*recall'));
      final frame = tester.getRect(
        find.descendant(of: box, matching: find.byType(Framed)),
      );
      final content = tester
          .getRect(
            find.descendant(of: box, matching: find.textContaining(name)),
          )
          .expandToInclude(
            tester.getRect(
              find.descendant(of: box, matching: find.byType(ClipRRect)).last,
            ),
          );
      expect(content.center.dx, closeTo(frame.center.dx, 0.6), reason: name);
      expect(content.center.dy, closeTo(frame.center.dy, 0.6), reason: name);
    }
  });
}
