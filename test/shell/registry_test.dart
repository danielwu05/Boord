import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/shell/page_top.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';
import '../helpers/shell.dart';

/// What the shell expects of the real modules.
void main() {
  final pages = [for (final module in registry) ...module.pages];

  test('page ids are unique, and pages have blocks or a builder', () {
    final ids = [for (final page in pages) page.id];
    expect(ids.toSet(), hasLength(ids.length));
    expect(
      ids,
      containsAll([
        'today', 'calendar', 'schedule', 'planner', 'cards', 'review', 'log', //
        'topics', 'diary', 'habits', 'gym', 'life', 'history', 'settings',
        'stats', 'exam', 'map', 'plan', 'reader', 'mail',
      ]),
    );
    for (final page in pages) {
      expect(page.builder != null && page.blocks.isNotEmpty, isFalse);
    }
  });

  test('block keys are unique on their page', () {
    void check(Iterable<String> keys) =>
        expect(keys.toSet(), hasLength(keys.length));
    for (final page in pages) {
      check([
        for (final block in page.blocks) block.key,
        if (page.id == todayPage)
          for (final module in registry)
            for (final block in module.todayBlocks) block.key,
      ]);
    }
  });

  test('the diary is private', () {
    expect(pages.singleWhere((page) => page.id == 'diary').private, isTrue);
  });

  for (final page in pages) {
    testWidgets('${page.id} starts with a PageTop', (tester) async {
      await pumpAt(tester, appPage(page.id), size: desktop);
      expect(find.byType(PageTop), findsOneWidget);
    });
  }

  testWidgets('the whole app starts', (tester) async {
    await pumpAt(tester, const Shell(), size: desktop);
    expect(tester.takeException(), isNull);
    expect(find.byType(PageHost), findsOneWidget);
  });
}
