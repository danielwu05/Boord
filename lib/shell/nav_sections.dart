import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'module.dart';
import 'nav.dart';
import 'registry.dart';

/// The navigation has fixed places for its labels, so they grow less than other
/// text, as in the wireframe.
const maxNavTextScale = 1.3;

/// Pages under a group, or beside the groups when [group] is null.
typedef NavSection = ({NavGroup? group, List<PageDef> pages});

/// The pages of the navigation: those above the groups, the groups, and those
/// below them.
final navSectionsProvider = Provider<List<NavSection>>((ref) {
  final pages = [
    for (final page in ref.watch(pagesProvider))
      if (page.inNavigation) page,
  ];
  final grouped = pages.indexWhere((page) => page.group != null);
  final split = grouped < 0 ? pages.length : grouped;
  return [
    (group: null, pages: pages.sublist(0, split)),
    for (final group in NavGroup.values)
      if (pages.where((page) => page.group == group).toList() case final list
          when list.isNotEmpty)
        (group: group, pages: list),
    (
      group: null,
      pages: [...pages.skip(split).where((page) => page.group == null)],
    ),
  ];
});

/// The pages in the tab bar. Ids of pages that are hidden or that this version
/// does not have stay in the settings but are left out here.
final pinnedPagesProvider = Provider<List<PageDef>>((ref) {
  final tabs = ref.watch(settingsProvider.select((s) => s.tabs));
  return List.unmodifiable([
    for (final id in tabs)
      if (ref.watch(pageProvider(id)) case final page? when page.inNavigation)
        page,
  ]);
});

/// Opens [page], unless it is already open as the navigation would open it, so
/// that a second tap loses nothing.
void openFromNavigation(BuildContext context, PageDef page) {
  final container = ProviderScope.containerOf(context, listen: false);
  final open = container.read(currentPageProvider).id == page.id;
  if (open && container.read(navProvider).args == null) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  } else {
    goTo(context, page.id);
  }
}

/// What screen readers say for a page's button.
String spokenPage(PageDef page, int badge) =>
    badge > 0 ? '${page.title}, ${full(badge)}' : page.title;

/// The logo and the name, at the top of narrow windows and of the sidebar.
class Brand extends StatelessWidget {
  const Brand({super.key, this.large = true});

  final bool large;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxNavTextScale,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        ExcludeSemantics(
          child: BorrdLogo(
            size: large ? const Size(30, 44) : const Size(24, 35),
          ),
        ),
        Flexible(child: Wordmark(size: large ? 29.6 : 23.2)),
      ],
    ),
  );
}

/// A small count on the accent colour.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Framed(
      color: tokens.accent,
      radius: 99,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      child: Text(
        cap(count),
        style: body(
          context,
          size: 11.5,
          weight: FontWeight.w700,
          color: tokens.onAccent,
        ),
      ),
    );
  }
}
