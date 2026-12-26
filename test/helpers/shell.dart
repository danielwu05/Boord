// Apart from pump.dart, because these import every feature.

import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows the page [pageId] of the app with the margins and scrolling that the
/// shell gives it, but without the navigation around it. [args] is what `goTo`
/// would have passed.
Widget appPage(String pageId, {Object? args}) =>
    PageHost(visit: Visit(pageId, args));

/// Where the last `goTo` led.
Visit currentVisit(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Navigator).first),
  listen: false,
).read(navProvider);
