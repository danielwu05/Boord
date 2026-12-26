import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import 'module.dart';
import 'registry.dart';

/// One stay on a page.
class Visit {
  const Visit(this.page, [this.args]);

  final String page;

  /// What was given to [goTo].
  final Object? args;
}

/// Where the user is. Read it to know; use [goTo] to move.
final navProvider = NotifierProvider<Nav, Visit>(Nav.new);

class Nav extends Notifier<Visit> {
  // Read once: changing the start page must not move the user.
  @override
  Visit build() => Visit(ref.read(settingsProvider).startPage);

  /// Never the same object twice, so each call starts the page afresh.
  void go(String page, {Object? args}) => state = Visit(page, args);

  @override
  bool updateShouldNotify(Visit previous, Visit next) => true;
}

/// The page the app opens on.
final startPageProvider = Provider<PageDef>((ref) {
  final id = ref.watch(settingsProvider.select((s) => s.startPage));
  return ref.watch(pageProvider(id)) ??
      ref.watch(pageProvider(todayPage)) ??
      ref.watch(pagesProvider).first;
});

/// The page on screen. It is the start page while the one that was asked for
/// is hidden or unknown.
final currentPageProvider = Provider<PageDef>(
  (ref) =>
      ref.watch(pageProvider(ref.watch(navProvider).page)) ??
      ref.watch(startPageProvider),
);

/// Opens the page [pageId] and closes any dialogs above it.
///
/// The page reads [args] with [argsOf], and starts afresh each time. Does
/// nothing when there is no such page or it is hidden, so ids from settings are
/// safe to pass.
void goTo(BuildContext context, String pageId, {Object? args}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(pageProvider(pageId)) == null) return;
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  container.read(navProvider.notifier).go(pageId, args: args);
}

/// What was given to [goTo] for the page around [context], or null when that
/// was nothing or not a [T]. Dialogs are not inside the page: read it before
/// opening them.
T? argsOf<T extends Object>(BuildContext context) {
  final args = context
      .dependOnInheritedWidgetOfExactType<VisitScope>()
      ?.visit
      .args;
  return args is T ? args : null;
}

/// Tells the page below it about its visit.
class VisitScope extends InheritedWidget {
  const VisitScope({super.key, required this.visit, required super.child});

  final Visit visit;

  @override
  bool updateShouldNotify(VisitScope old) => visit != old.visit;
}

/// While it is on screen, the system's back button calls [onBack] instead of
/// leaving the page. For steps within a page, such as a card being reviewed.
/// With several, the newest one is asked.
class OnBack extends ConsumerStatefulWidget {
  const OnBack({super.key, required this.onBack, required this.child});

  /// Null leaves the button to the shell.
  final VoidCallback? onBack;
  final Widget child;

  @override
  ConsumerState<OnBack> createState() => _OnBackState();
}

class _OnBackState extends ConsumerState<OnBack> {
  late final BackSteps _steps;

  @override
  void initState() {
    super.initState();
    _steps = ref.read(backStepsProvider);
    _steps._active.add(this);
  }

  @override
  void dispose() {
    _steps._active.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

final backStepsProvider = Provider<BackSteps>((ref) => BackSteps());

/// The [OnBack]s on screen, oldest first.
class BackSteps {
  final _active = <_OnBackState>[];

  /// Takes one step back within the page. False when there is none.
  bool take() {
    for (final step in _active.reversed) {
      if (step.widget.onBack case final onBack?) {
        onBack();
        return true;
      }
    }
    return false;
  }
}
