import 'package:flutter/widgets.dart';

import '../ui/ui.dart';

/// Free space below the content of a page that scrolls by itself, so that the
/// quick capture button never covers its end.
const pageEnd = 76.0;

/// The top of every page: its title, a line above it and its actions.
///
/// Use it instead of `PageHeader`. It adds the button that edits the layout
/// and keeps clear of the buttons that float over the page.
class PageTop extends StatelessWidget {
  const PageTop({
    super.key,
    required this.title,
    this.sub,
    this.actions = const [],
  });

  final String title;
  final String? sub;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final added = PageTopActions._of(context);
    return Padding(
      // On narrow windows the brand bar leaves room for them.
      padding: EdgeInsets.only(
        right: ScreenSize.of(context).isNarrow ? 0 : 112,
      ),
      child: PageHeader(
        title: title,
        sub: sub,
        actions: [...actions, ...added],
        // The button for the layout is at the right on every page.
        actionsAtEnd: added.isNotEmpty,
      ),
    );
  }
}

/// Actions that the shell adds to the [PageTop] below it.
class PageTopActions extends InheritedWidget {
  const PageTopActions({
    super.key,
    required this.actions,
    required super.child,
  });

  final List<Widget> actions;

  static List<Widget> _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageTopActions>()?.actions ??
      const [];

  @override
  bool updateShouldNotify(PageTopActions old) => true;
}
