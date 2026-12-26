import 'package:borrd/data/providers.dart';
import 'package:borrd/features/cards/cards_module.dart';
import 'package:borrd/shell/module.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../review/support.dart';

const _module = CardsModule();

final _badge = Provider((ref) => _module.badge(ref, 'cards'));
final _search = Provider.family<List<SearchHit>, String>(
  (ref, query) => _module.search(ref, query),
);

void main() {
  testWidgets('badge and search', (tester) async {
    final world = World();
    final topic = world.topic('Physics');
    final first = world.card(topic, 'What is entropy?', back: 'Disorder');
    final second = world.card(topic, 'Disorder?', back: 'Entropía');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(world.store),
        clockProvider.overrideWithValue(world.clock),
      ],
    );
    final badge = container.listen(_badge, (_, _) {});
    expect(badge.read(), 0);
    await tester.pump();
    expect(badge.read(), 2);

    List<SearchHit> find(String query) => container.read(_search(query));
    expect([for (final h in find('disorder')) h.args], [second, first]);
    expect([for (final h in find('ENTROPIA')) h.args], [second]);
    expect(find('entropy').single.sub, 'Physics');
    expect(find('').single.kind, SearchHit.actions);
    expect(find('new flash').single.title, 'New flashcard');
    expect(find('zebra'), isEmpty);
    container.dispose();
  });
}
