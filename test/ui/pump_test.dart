import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
  Matcher failsWith(String text) => throwsA(
    isA<TestFailure>().having((e) => e.message, 'message', contains(text)),
  );

  testWidgets('pumpAt sets the size and text scale', (tester) async {
    late MediaQueryData media;
    late ScreenSize screen;
    await pumpAt(
      tester,
      Builder(
        builder: (context) {
          media = MediaQuery.of(context);
          screen = ScreenSize.of(context);
          return const SizedBox();
        },
      ),
      size: tablet,
      textScale: 1.6,
    );
    expect(media.size, tablet);
    expect(media.textScaler.scale(10), 16);
    expect(screen, ScreenSize.tablet);
  });

  testWidgets('real fonts are measured', (tester) async {
    await pumpAt(tester, const Center(child: Text('iiiiiiiiii')));
    // The placeholder test font would make this 160 wide.
    expect(tester.getSize(find.text('iiiiiiiiii')).width, lessThan(80));
  });

  testWidgets('overflow is reported with the size it happens at', (
    tester,
  ) async {
    await expectLater(
      expectNoOverflowEverywhere(
        tester,
        (_) => const Row(children: [SizedBox(width: 500, height: 10)]),
      ),
      failsWith('390x844 at 100%'),
    );
  });

  testWidgets('silently cut text is reported', (tester) async {
    await expectLater(
      expectNoOverflowEverywhere(
        tester,
        (_) => const Center(child: SizedBox(height: 8, child: Text('Topic'))),
      ),
      failsWith('Topic'),
    );
  });

  testWidgets('overflow further down a list is reported', (tester) async {
    await expectLater(
      expectNoOverflowEverywhere(
        tester,
        (_) => ListView.builder(
          itemCount: 60,
          itemBuilder: (_, i) => Row(
            children: [SizedBox(width: i == 59 ? 2000 : 10, height: 100)],
          ),
        ),
      ),
      failsWith('overflowed'),
    );
  });
}
