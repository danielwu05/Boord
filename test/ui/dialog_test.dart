import 'package:borrd/ui/ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
  String? result;

  Future<void> open(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
    String title = 'Add topic',
    Widget? child,
  }) async {
    result = 'none';
    await pumpAt(
      tester,
      Builder(
        builder: (context) => Center(
          child: Btn(
            'Open',
            onPressed: () async => result = await showBorrdDialog<String>(
              context,
              title: title,
              builder: (context) =>
                  child ??
                  Btn('Save', onPressed: () => Navigator.pop(context, 'saved')),
            ),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Rect panel(WidgetTester tester) =>
      tester.getRect(find.byKey(const Key('dialog')));

  testWidgets('is a bottom sheet up to 640', (tester) async {
    await open(tester, size: const Size(640, 800));
    expect(panel(tester).left, 0);
    expect(panel(tester).right, 640);
    expect(panel(tester).bottom, 800);
    expect(panel(tester).top, greaterThan(400));
  });

  testWidgets('is centred above 640', (tester) async {
    await open(tester, size: const Size(641, 800));
    expect(panel(tester).center.dx, moreOrLessEquals(320.5));
    expect(panel(tester).center.dy, moreOrLessEquals(400));
    expect(panel(tester).width, lessThan(641));
    await open(tester, size: desktop);
    expect(panel(tester).width, 660);
  });

  testWidgets('returns the result', (tester) async {
    await open(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, 'saved');
  });

  testWidgets('closes with Close, Escape and a tap outside', (tester) async {
    final ways = <Future<void> Function()>[
      () => tester.tap(find.text('Close')),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.tapAt(const Offset(10, 10)),
    ];
    for (final close in ways) {
      await open(tester);
      await close();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dialog')), findsNothing);
      expect(result, isNull);
    }
  });

  testWidgets('Escape closes it from inside a text field', (tester) async {
    await open(tester, child: const TextInput(autofocus: true));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dialog')), findsNothing);
  });

  testWidgets('focus returns to the button that opened it', (tester) async {
    await pumpAt(
      tester,
      Builder(
        builder: (context) => Column(
          children: [
            Btn('Before', onPressed: () {}),
            Btn(
              'Open',
              onPressed: () => showBorrdDialog<void>(
                context,
                title: 'Topic',
                builder: (_) => const TextInput(autofocus: true),
              ),
            ),
          ],
        ),
      ),
    );
    Finder ring() => find.ancestor(
      of: find.text('Open'),
      matching: find.byWidgetPredicate((w) => w is FocusRing && w.visible),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(ring(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(ring(), findsOneWidget);
  });

  testWidgets('stays above the on-screen keyboard', (tester) async {
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(panel(tester).bottom, 544);
  });

  testWidgets('long content scrolls at every size', (tester) async {
    for (final size in [phone, tablet, desktop]) {
      for (final scale in [1.0, 1.6]) {
        await open(
          tester,
          size: size,
          textScale: scale,
          title: 'A long title for this dialog ' * 3,
          child: Column(
            children: [for (var i = 0; i < 40; i++) ListRow(text: 'Row $i')],
          ),
        );
        expect(tester.takeException(), isNull);
        expect(panel(tester).height, lessThanOrEqualTo(size.height * 0.9));
        await tester.scrollUntilVisible(
          find.text('Row 39'),
          300,
          scrollable: find.descendant(
            of: find.byKey(const Key('dialog')),
            matching: find.byType(Scrollable),
          ),
        );
      }
    }
  });
}
