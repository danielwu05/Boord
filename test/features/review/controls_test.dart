import 'package:borrd/features/review/controls.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

void main() {
  testWidgets('keys do nothing while the user types', (tester) async {
    final pressed = <Object>[];
    await pumpAt(
      tester,
      ReviewKeys(
        step: 0,
        onReveal: () => pressed.add('reveal'),
        onGrade: pressed.add,
        child: const Column(children: [TextInput()]),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(pressed, [4, 'reveal']);
    await tester.tap(find.byType(TextInput));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(pressed, hasLength(2));
  });
}
