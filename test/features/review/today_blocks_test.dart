import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/features/review/due.dart';
import 'package:borrd/features/review/today_blocks.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'support.dart';

void main() {
  late World world;

  setUp(() => world = World());

  const both = Column(children: [ReviewBlock(), RecapBlock()]);

  testWidgets('a new install', (tester) async {
    await pumpAt(tester, onPage(both));
    await tester.pump();
    expect(find.textContaining('Log a study session to start'), findsOneWidget);
    expect(find.textContaining('Nothing to revisit yet.'), findsOneWidget);
    final start = tester.widget<Btn>(
      find.widgetWithText(Btn, 'Start review session'),
    );
    expect(start.onPressed, isNull);
    await expectNoOverflowEverywhere(tester, (_) => onPage(both));
  });

  testWidgets('the queue is not built before the first frame', (tester) async {
    world.card(world.topic('Entropy'), 'Q1');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(world.store),
        clockProvider.overrideWithValue(world.clock),
      ],
    );
    final due = container.listen(dueProvider, (_, _) {});
    expect(due.read(), isNull);
    await tester.pump();
    expect(due.read()!.dueCards, hasLength(1));
    container.dispose();
  });

  testWidgets('due reviews by topic', (tester) async {
    final topic = world.topic('Entropy');
    world.reviewed(topic, daysAgo: 40);
    world.reviewed(world.card(topic, 'Q1'), daysAgo: 40);
    world.card(topic, 'Q2');
    await pumpAt(tester, onPage(both));
    await tester.pump();
    expect(find.text('Entropy'), findsNWidgets(2));
    final numbers = tester.widgetList<BigNumber>(find.byType(BigNumber));
    expect([for (final n in numbers) n.value], ['3', '2']);
    expect(find.text('40 days ago'), findsOneWidget);
    await tester.choose('Review these topics');
    expect(visitOf(tester).page, 'review');
    expect(visitOf(tester).args, ItemKind.topic);
  });

  testWidgets('long names fit', (tester) async {
    for (var i = 0; i < 7; i++) {
      final topic = world.topic(
        'Thermodynamics and statistical mechanics of irreversible processes, '
        'part $i',
      );
      world.reviewed(topic, daysAgo: 60);
    }
    await expectNoOverflowEverywhere(tester, (_) => onPage(both));
  });
}
