import 'package:borrd/core/clock.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/app_frame.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

/// A module with whatever a test needs.
class FakeModule extends FeatureModule {
  const FakeModule({this.pages = const [], this.todayBlocks = const []});

  @override
  final List<PageDef> pages;
  @override
  final List<BlockDef> todayBlocks;
}

BlockDef fakeBlock(String key) =>
    BlockDef(key: key, title: key, builder: (_) => Text('block $key'));

PageDef fakePage(String id, String title, {bool private = false}) => PageDef(
  id: id,
  title: title,
  icon: Icons.circle_outlined,
  private: private,
  builder: (_) => Text('page $id'),
);

/// Shows [child] in a scrolling page with modules of the test's choice. `goTo`
/// changes `navProvider`, which the returned container gives.
Future<ProviderContainer> pumpWith(
  WidgetTester tester,
  Widget child, {
  required Store store,
  required Clock clock,
  List<FeatureModule>? modules,
  Object? args,
  Size size = desktop,
}) async {
  await loadFonts(tester);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        if (modules != null) modulesProvider.overrideWithValue(modules),
      ],
      child: MaterialApp(
        builder: (context, child) => AppFrame(
          tokens: resolveStyle(
            id: StyleId.classic,
            brightness: Brightness.light,
          ),
          child: child!,
        ),
        home: VisitScope(
          visit: Visit('test', args),
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(tester.element(find.byWidget(child)));
}
