import 'package:borrd/shell/block_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('packs rows in reading order, also where that leaves a gap', () {
    // Small, medium, small, large, small in three columns.
    expect(packBlocks([1, 2, 1, 3, 1], 3), [
      (row: 0, column: 0, span: 1),
      (row: 0, column: 1, span: 2),
      (row: 1, column: 0, span: 1),
      (row: 2, column: 0, span: 3),
      (row: 3, column: 0, span: 1),
    ]);
  });

  test('spans never exceed the columns', () {
    expect(packBlocks([1, 2, 4], 1), [
      (row: 0, column: 0, span: 1),
      (row: 1, column: 0, span: 1),
      (row: 2, column: 0, span: 1),
    ]);
  });

  test('a block alone in its row takes all of it when allowed', () {
    expect(packBlocks([1, 2, 1], 2, mayFill: [true, false, false]), [
      (row: 0, column: 0, span: 2),
      (row: 1, column: 0, span: 2),
      (row: 2, column: 0, span: 1),
    ]);
    expect(packBlocks([1, 2], 2, mayFill: [true, false]), [
      (row: 0, column: 0, span: 2),
      (row: 1, column: 0, span: 2),
    ]);
  });

  testWidgets('blocks in a row are equally high, also with LayoutBuilder', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: BlockGrid(
            columns: 2,
            spans: const [1, 1, 2],
            children: [
              const SizedBox(key: Key('a'), height: 50),
              LayoutBuilder(
                key: const Key('b'),
                builder: (_, _) => const SizedBox(height: 120),
              ),
              const SizedBox(key: Key('c'), height: 30),
            ],
          ),
        ),
      ),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    final c = tester.getRect(find.byKey(const Key('c')));
    expect(a, const Rect.fromLTWH(0, 0, 392, 120));
    expect(b, const Rect.fromLTWH(408, 0, 392, 120));
    expect(c, const Rect.fromLTWH(0, 136, 800, 30));
  });
}
