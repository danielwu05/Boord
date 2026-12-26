import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
    onTap: () => ref
        .read(taskRepoProvider)
        .save(
          const Task(id: '', title: 'New'),
          message: 'Test',
        ),
    child: Text(
      '${ref.watch(todayProvider)} ${ref.watch(tasksProvider).length}',
      style: const TextStyle(fontSize: 10),
    ),
  );
}

void main() {
  testWidgets('starts with an empty store and a fixed time', (tester) async {
    await pumpAt(tester, const _Probe());
    expect(find.text('2026-12-26 0'), findsOneWidget);
    await tester.tap(find.byType(_Probe));
    await tester.pump();
    expect(find.text('2026-12-26 1'), findsOneWidget);
    await pumpAt(tester, const _Probe());
    expect(find.text('2026-12-26 0'), findsOneWidget);
  });

  testWidgets('uses the store and clock it is given', (tester) async {
    final clock = FakeClock(DateTime(2027, 1, 2));
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    await pumpAt(tester, const _Probe(), store: store, clock: clock);
    await tester.tap(find.byType(_Probe));
    await pumpAt(tester, const _Probe(), store: store, clock: clock);
    expect(find.text('2027-01-02 1'), findsOneWidget);
  });

  testWidgets('useStore also reaches the overflow check', (tester) async {
    final clock = FakeClock(DateTime(2027, 1, 2));
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    useStore(store, clock: clock);
    await expectNoOverflowEverywhere(tester, (_) => const _Probe());
    expect(find.text('2027-01-02 0'), findsOneWidget);
  });
}
