import 'package:borrd/core/day.dart';
import 'package:borrd/shell/day_input.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

/// Computers have a tighter density than phones, which must not move the text.
void main() {
  testWidgets('text is in the middle of its box, as high as the other inputs', (
    tester,
  ) async {
    for (final style in StyleId.values) {
      for (final scale in [0.8, 1.0, 1.3, 1.6]) {
        await pumpAt(
          tester,
          SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextInput(key: const Key('typed'), initialValue: 'Topic'),
                const TextInput(key: Key('hint'), hint: 'Topic'),
                SelectInput<int>(
                  key: const Key('choice'),
                  options: const [(1, 'Topic')],
                  value: 1,
                  onChanged: (_) {},
                ),
                DayInput(
                  key: const Key('day'),
                  value: Day(2026, 1, 1),
                  onChanged: (_) {},
                ),
                const Row(
                  children: [
                    BesideInput(key: Key('beside'), child: Text('Topic')),
                  ],
                ),
              ],
            ),
          ),
          style: style,
          textScale: scale,
        );
        await tester.pumpAndSettle();
        final reason = '${style.name} at $scale';
        Rect box(String key) => tester.getRect(find.byKey(Key(key)));
        Rect text(String key, Finder text) => tester.getRect(
          find.descendant(of: find.byKey(Key(key)), matching: text),
        );
        final typed = text('typed', find.byType(EditableText));
        final hint = text('hint', find.text('Topic'));
        final choice = text('choice', find.text('Topic'));
        for (final (key, line) in [
          ('typed', typed),
          ('hint', hint),
          ('choice', choice),
        ]) {
          expect(
            line.center.dy,
            moreOrLessEquals(box(key).center.dy, epsilon: 0.51),
            reason: '$key in $reason',
          );
          expect(
            line.left - box(key).left,
            choice.left - box('choice').left,
            reason: '$key in $reason',
          );
        }
        for (final key in ['typed', 'hint', 'day', 'beside']) {
          expect(
            box(key).height,
            moreOrLessEquals(box('choice').height, epsilon: 0.01),
            reason: '$key in $reason',
          );
        }
      }
    }
  }, variant: TargetPlatformVariant.all());

  testWidgets(
    'several lines have the same space above and below on every system',
    (tester) async {
      await pumpAt(
        tester,
        const Column(
          children: [TextInput(initialValue: 'a\nb\nc', maxLines: 3)],
        ),
      );
      final box = tester.getRect(find.byType(TextInput));
      final text = tester.getRect(find.byType(EditableText));
      expect(text.top - box.top, 10);
      expect(box.bottom - text.bottom, 10);
    },
    variant: TargetPlatformVariant.all(),
  );
}
