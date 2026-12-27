import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/module.dart';
import '../../shell/nav.dart';
import '../../shell/registry.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// Shortcuts to the pages the user opens most.
class QuickAccess extends ConsumerStatefulWidget {
  const QuickAccess({super.key});

  @override
  ConsumerState<QuickAccess> createState() => _QuickAccessState();
}

class _QuickAccessState extends ConsumerState<QuickAccess> {
  bool _editing = false;

  void _toggle(PageDef page) {
    final settings = ref.read(settingsProvider);
    // Ids that lead nowhere now are kept: a locked diary comes back.
    final pages = [...settings.quickAccess];
    final removed = pages.remove(page.id);
    if (!removed) pages.add(page.id);
    ref
        .read(settingsRepoProvider)
        .save(
          settings.copyWith(quickAccess: pages),
          base: settings,
          message: removed
              ? 'Removed ${page.title} from quick access'
              : 'Added ${page.title} to quick access',
        );
  }

  @override
  Widget build(BuildContext context) {
    final chosen = ref.watch(settingsProvider.select((s) => s.quickAccess));
    final pages = {
      for (final page in ref.watch(pagesProvider))
        if (page.id != todayPage) page.id: page,
    };
    final shown = [for (final id in chosen) ?pages[id]];
    return Block(
      title: 'Quick access',
      trailing: Btn(
        _editing ? 'Done' : 'Edit',
        small: true,
        onPressed: () => setState(() => _editing = !_editing),
      ),
      child: _editing
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final page in pages.values)
                      TagPill(
                        page.title,
                        selected: chosen.contains(page.id),
                        onTap: () => tryWrite(context, () => _toggle(page)),
                      ),
                  ],
                ),
                Text(
                  'Pick the pages you open most.',
                  style: body(
                    context,
                    size: 13.6,
                    color: BorrdTheme.of(context).mute,
                  ),
                ),
              ],
            )
          : shown.isEmpty
          ? const Empty('No shortcuts yet. Press Edit to pick pages.')
          : _Tiles(shown),
    );
  }
}

/// As many equal columns as fit.
class _Tiles extends StatelessWidget {
  const _Tiles(this.pages);

  final List<PageDef> pages;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 8.0;
      final least = MediaQuery.textScalerOf(context).scale(16) * 7.5;
      final columns = max(1, ((box.maxWidth + gap) / (least + gap)).floor());
      return Column(
        spacing: gap,
        children: [
          for (var from = 0; from < pages.length; from += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  for (var i = from; i < from + columns; i++)
                    Expanded(
                      child: i < pages.length
                          ? _Tile(pages[i])
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Tile extends ConsumerWidget {
  const _Tile(this.page);

  final PageDef page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final badge = ref.watch(badgeProvider(page.id));
    return Pressable(
      onTap: () => goTo(context, page.id),
      label: badge > 0 ? '${page.title}, ${full(badge)}' : page.title,
      minSize: 68,
      radius: tokens.r2,
      builder: (context, active) => Framed(
        color: active ? tokens.fill2 : tokens.fill,
        borderColor: active ? tokens.accent : tokens.line,
        borderWidth: max(1, tokens.borderWidth),
        radius: tokens.r2,
        padding: const EdgeInsets.all(6),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Icon(
                  page.icon,
                  size: 22,
                  color: tokens.ink,
                  applyTextScaling: true,
                ),
                Text(
                  page.title,
                  textAlign: TextAlign.center,
                  style: body(context, size: 13.6),
                ),
              ],
            ),
            if (badge > 0)
              Positioned(
                top: 0,
                right: 0,
                child: Framed(
                  color: tokens.accent,
                  radius: 99,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    cap(badge),
                    style: body(
                      context,
                      size: 12,
                      weight: FontWeight.w700,
                      color: tokens.onAccent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
