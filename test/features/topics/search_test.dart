import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/habits/habits_module.dart';
import 'package:borrd/features/log/log_module.dart';
import 'package:borrd/features/topics/topics_module.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/shell/registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('search finds habits, topics by name and notes, and sessions', () {
    final clock = FakeClock(DateTime(2026, 12, 26, 10));
    final store = Store.memory(clock: clock);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        modulesProvider.overrideWithValue(const [
          LogModule(),
          TopicsModule(),
          HabitsModule(),
        ]),
      ],
    );
    addTearDown(store.close);
    addTearDown(container.dispose);
    late Topic lens;
    container.read(reposProvider).commit('seed', (batch) {
      batch.save(const Topic(id: '', name: 'Waves', notes: 'like a lens'));
      lens = batch.save(const Topic(id: '', name: 'Lenses'));
      batch.save(const Habit(id: '', name: 'Clean the lens'));
      for (final topicId in [lens.id, 'gone']) {
        batch.save(
          StudySession(
            id: '',
            topicId: topicId,
            minutes: 5,
            notes: 'Lens equation',
            at: clock.now(),
          ),
        );
      }
    });

    List<String> find(String query) => [
      for (final hit in container.read(searchProvider(query)))
        '${hit.kind}: ${hit.title}',
    ];
    expect(find(''), [
      'Actions: Log a session',
      'Actions: New topic',
      'Actions: New habit',
    ]);
    expect(
      find('lens'),
      unorderedEquals([
        'Study sessions: Lenses',
        'Study sessions: Deleted topic',
        'Topics: Lenses',
        'Topics: Waves',
        'Habits: Clean the lens',
      ]),
    );
    expect(
      find('lens').where((hit) => hit.startsWith('Topics')).first,
      'Topics: Lenses',
    );
  });
}
