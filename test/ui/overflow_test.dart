import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

const long = 'Thermodynamics and statistical mechanics for engineers';

/// A page with [child] in a box that is too small for [long] at any size.
WidgetBuilder small(Widget child, {double height = 200}) =>
    (_) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 240, height: height, child: child),
    );

void main() {
  Matcher failsWith(String text) => throwsA(
    isA<TestFailure>().having((e) => e.message, 'message', contains(text)),
  );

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

  group('cut text fails:', () {
    final cases = <String, Widget>{
      'clip': const Text(long, maxLines: 1, overflow: TextOverflow.clip),
      'fade': const Text(long, maxLines: 1, overflow: TextOverflow.fade),
      'fade without wrapping': const Text(
        long,
        softWrap: false,
        overflow: TextOverflow.fade,
      ),
      'an ellipsis that nothing opens': const Text(
        long,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      'an ellipsis without a line limit': const Text(
        long,
        overflow: TextOverflow.ellipsis,
      ),
      'an unmarked ellipsis in a tappable parent': Pressable(
        onTap: () {},
        builder: (_, _) =>
            const Text(long, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      'an unmarked ExpandableText in a tappable parent': Pressable(
        onTap: () {},
        builder: (_, _) => const ExpandableText(long),
      ),
      'a marked ellipsis with nothing to tap': const OpensInFull(
        child: Text(long, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      'a mark outside the tappable parent': OpensInFull(
        child: Pressable(
          onTap: () {},
          builder: (_, _) =>
              const Text(long, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      'a marked clip': Pressable(
        onTap: () {},
        builder: (_, _) => const OpensInFull(
          child: Text(long, maxLines: 1, overflow: TextOverflow.clip),
        ),
      ),
    };
    cases.forEach((name, child) {
      testWidgets(name, (tester) async {
        await expectLater(
          expectNoOverflowEverywhere(tester, small(child)),
          failsWith('1366x768 at 100%: "$long"'),
        );
      });
    });

    testWidgets('a clipping parent', (tester) async {
      await expectLater(
        expectNoOverflowEverywhere(
          tester,
          small(
            height: 30,
            const ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                maxHeight: double.infinity,
                child: Text(long),
              ),
            ),
          ),
        ),
        failsWith('1366x768 at 100%: "$long"'),
      );
    });

    testWidgets('a clipping parent around a scrolling area', (tester) async {
      await expectLater(
        expectNoOverflowEverywhere(
          tester,
          small(
            height: 30,
            const ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                maxHeight: 200,
                child: SingleChildScrollView(child: Text(long)),
              ),
            ),
          ),
        ),
        failsWith(long),
      );
    });
  });

  group('allowed:', () {
    final cases = <String, Widget>{
      'an ExpandableText that opens': const ExpandableText(long),
      'a marked ellipsis in a tappable parent': Pressable(
        onTap: () {},
        builder: (_, _) => const OpensInFull(
          child: Text(long, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      'a line limit that is not reached': const Text('Topic', maxLines: 1),
      'text that fits its clipping parent': const ClipRect(child: Text(long)),
      'text at the edge of a scrolling area': const SizedBox(
        height: 30,
        child: SingleChildScrollView(child: Text(long)),
      ),
      'hidden text': const Offstage(
        child: Text(long, maxLines: 1, overflow: TextOverflow.clip),
      ),
    };
    cases.forEach((name, child) {
      testWidgets(name, (tester) async {
        await expectNoOverflowEverywhere(tester, small(child));
      });
    });
  });

  group('scrolling', () {
    Widget broken() => const SizedBox(
      width: 60,
      height: 20,
      child: Row(children: [SizedBox(width: 90)]),
    );

    testWidgets('reaches the end of a horizontal list', (tester) async {
      await expectLater(
        expectNoOverflowEverywhere(
          tester,
          (_) => ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: 60,
            itemBuilder: (_, i) =>
                i == 59 ? broken() : const SizedBox(width: 100),
          ),
        ),
        failsWith('overflowed'),
      );
    });

    testWidgets('reaches the end of a list inside a later part of a list', (
      tester,
    ) async {
      await expectLater(
        expectNoOverflowEverywhere(
          tester,
          (_) => ListView.builder(
            itemCount: 40,
            itemBuilder: (_, i) => SizedBox(
              height: 100,
              child: i < 39
                  ? null
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: 60,
                      itemBuilder: (_, j) =>
                          j == 59 ? broken() : const SizedBox(width: 100),
                    ),
            ),
          ),
        ),
        failsWith('overflowed'),
      );
    });

    testWidgets('also covers what lies before the starting position', (
      tester,
    ) async {
      final controllers = <ScrollController>[];
      addTearDown(() {
        for (final controller in controllers) {
          controller.dispose();
        }
      });
      await expectLater(
        expectNoOverflowEverywhere(tester, (_) {
          final controller = ScrollController(initialScrollOffset: 4000);
          controllers.add(controller);
          return ListView.builder(
            controller: controller,
            itemCount: 60,
            itemBuilder: (_, i) => i == 0
                ? const Row(children: [SizedBox(width: 2000, height: 100)])
                : const SizedBox(height: 100),
          );
        }),
        failsWith('overflowed'),
      );
    });

    testWidgets('fails when a list is too long to check', (tester) async {
      await expectLater(
        expectNoOverflowEverywhere(
          tester,
          (_) => ListView.builder(
            itemBuilder: (_, i) => const SizedBox(height: 100),
          ),
        ),
        failsWith('50 screens'),
      );
    });
  });
}
