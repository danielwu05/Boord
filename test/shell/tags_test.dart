import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/shell/edit_tags.dart';
import 'package:borrd/shell/tags.dart';
import 'package:borrd/theme/contrast.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
  test('the outline of any colour stands out in every style', () {
    for (final style in StyleId.values) {
      for (final brightness in Brightness.values) {
        final tokens = resolveStyle(id: style, brightness: brightness);
        final colours = {
          for (final rgb in Tag.firstTagColors) Color(0xff000000 | rgb),
        };
        for (final color in {
          ...colours,
          tokens.card,
          const Color(0xffffffff),
          const Color(0xffffff00),
          const Color(0xff000000),
        }) {
          final edge = standOut(color, card: tokens.card, ink: tokens.ink);
          expect(
            contrast(edge, tokens.card),
            greaterThanOrEqualTo(leastContrast),
            reason: '$color in ${style.name} ${brightness.name}',
          );
          // The ones new tags start with are used as they are.
          if (colours.contains(color)) expect(edge, color);
        }
      }
    }
  });

  test('a new tag starts with a colour that is used least', () {
    const first = Tag.firstTagColors;
    Tag tag(int i) => Tag(id: '$i', name: '$i', color: first[i]);
    expect(nextTagColor([]), first[0]);
    expect(nextTagColor([tag(0), tag(2)]), first[1]);
    final all = [for (var i = 0; i < first.length; i++) tag(i)];
    expect(nextTagColor([...all, tag(0)]), first[1]);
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
    expect(dot(), const Color(0xff2f7de1));
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    // A name that is being changed survives.
    await tester.enterText(find.byType(EditableText), 'Exams');
    await tester.tap(find.bySemanticsLabel('Colour of the tag Exam: #2f7de1'));
    await tester.pumpAndSettle();
    // Top right of the area is the purest shade of the hue.
    final area = find.byKey(const Key('colour area'));
    await tester.tapAt(tester.getTopRight(area) + const Offset(-1, 1));
    await tester.pump();
    final code = tester.widget<EditableText>(find.byType(EditableText).last);
    final picked = readHex(code.controller.text)!;
    final shade = HSVColor.fromColor(picked);
    expect(shade.saturation, greaterThan(0.98));
    expect(shade.value, greaterThan(0.98));
    expect(shade.hue, closeTo(214, 2));
    // Nothing is stored before the user wants it.
    expect(repo.get(exam.id)!.color, exam.color);
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(repo.get(exam.id)!.color, rgbOf(picked));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      repo.get(exam.id),
      exam.copyWith(name: 'Exams', color: rgbOf(picked)),
    );
    expect(dot(), picked);
  });
}
