import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/shell/edit_tags.dart';
import 'package:borrd/shell/tags.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  test('every tag colour stands out in every style', () {
    for (final style in StyleId.values) {
      for (final brightness in Brightness.values) {
        final card = resolveStyle(id: style, brightness: brightness).card;
        for (final (color, name) in tagColors) {
          expect(
            _contrast(color, card),
            greaterThanOrEqualTo(3),
            reason: '$name in ${style.name} ${brightness.name}',
          );
        }
      }
    }
  });

  test('a new tag gets a colour that is used least', () {
    Tag tag(int i) => Tag(id: '$i', name: '$i', colorIndex: i);
    expect(nextTagColor([]), 0);
    expect(nextTagColor([tag(0), tag(2)]), 1);
    final all = [for (var i = 0; i < tagColors.length; i++) tag(i)];
    expect(nextTagColor([...all, tag(0)]), 1);
  });

  testWidgets('the user picks the colour of a tag', (tester) async {
    final clock = FakeClock(testTime);
    final store = Store.memory(clock: clock);
    addTearDown(store.close);
    final repo = Repos(store, clock: clock).of(RecordTypes.tag);
    final exam = repo.save(
      const Tag(id: '', name: 'Exam'),
      message: 'x',
    );
    await pumpAt(
      tester,
      Consumer(
        builder: (context, ref, _) => Column(
          children: [
            const EditTagsPill(),
            TagChips(ids: [exam.id], tags: ref.watch(tagsProvider)),
          ],
        ),
      ),
      store: store,
      clock: clock,
    );
    Color dot() => tester
        .widget<Dot>(
          find.descendant(
            of: find.byType(TagChips),
            matching: find.byType(Dot),
          ),
        )
        .color;
    expect(dot(), tagColors[0].$1);
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    // A name that is being changed survives.
    await tester.enterText(find.byType(EditableText), 'Exams');
    await tester.tap(find.bySemanticsLabel('Colour of the tag Exam: Blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pink'));
    await tester.pumpAndSettle();
    expect(repo.get(exam.id)!.colorIndex, 3);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(repo.get(exam.id), exam.copyWith(name: 'Exams', colorIndex: 3));
    expect(dot(), tagColors[3].$1);
  });
}
