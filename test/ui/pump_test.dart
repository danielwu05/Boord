import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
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
}
