import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'module.dart';
import 'nav.dart';
import 'nav_sections.dart';
import 'registry.dart';

/// Whether the user hid the sidebar on this device.
final sidebarHiddenProvider = NotifierProvider<SidebarHidden, bool>(
  SidebarHidden.new,
);

class SidebarHidden extends Notifier<bool> {
  static const _key = 'sidebar_hidden';

  @override
  bool build() => ref.watch(storeProvider).deviceValue(_key) != null;

  void toggle() {
    state = !state;
    ref.read(storeProvider).setDeviceValue(_key, state ? 'yes' : null);
  }
}

/// Hides the sidebar, or brings it back. It is beside the logo in both cases.
class SidebarButton extends ConsumerWidget {
  const SidebarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final hidden = ref.watch(sidebarHiddenProvider);
    return Pressable(
      onTap: ref.read(sidebarHiddenProvider.notifier).toggle,
      label: hidden ? 'Show side menu' : 'Hide side menu',
      minSize: 44,
      radius: tokens.r2,
      ringInside: true,
      builder: (_, active) => Framed(
        color: active ? tokens.fill2 : null,
        radius: tokens.r2,
        child: SizedBox.square(
          dimension: 44,
          child: Transform.flip(
            flipX: true,
            child: Icon(
              hidden ? Icons.view_sidebar_outlined : Icons.view_sidebar,
              size: 22,
              color: tokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// The navigation of wide windows. One group is open at a time.
class Sidebar extends ConsumerStatefulWidget {
  const Sidebar({super.key, required this.showBadges});

  final bool showBadges;

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  late NavGroup? _open;

  @override
  void initState() {
    super.initState();
    _open = ref.read(currentPageProvider).group;
  }

  int _badge(PageDef page) =>
      widget.showBadges ? ref.watch(badgeProvider(page.id)) : 0;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final current = ref.watch(currentPageProvider);
    ref.listen(currentPageProvider, (_, page) {
      if (page.group != null) setState(() => _open = page.group);
    });
    final sections = ref.watch(navSectionsProvider);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final insets = MediaQuery.paddingOf(context);
    const edges = EdgeInsets.symmetric(horizontal: 10);

    Widget pages(NavSection section) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        for (final page in section.pages)
          _PageButton(
            page: page,
            current: page.id == current.id,
            badge: _badge(page),
          ),
      ],
    );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxNavTextScale,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Pages',
        child: Container(
          width: 220 * scale.clamp(1, maxNavTextScale) + insets.left,
          padding: insets.copyWith(right: 0),
          decoration: BoxDecoration(
            color: tokens.side,
            border: Border(
              right: BorderSide(
                color: tokens.line,
                width: max(1, tokens.borderWidth),
              ),
            ),
          ),
          child: CustomScrollView(
            primary: false,
            slivers: [
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(18, 16, 10, 10),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(child: Brand(large: false)),
                      SidebarButton(),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: edges,
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 2,
                    children: [
                      for (final section in sections.take(sections.length - 1))
                        if (section.group case final group?) ...[
                          _GroupButton(
                            group: group,
                            open: group == _open,
                            current: group == current.group,
                            badge: group == _open
                                ? 0
                                : section.pages.fold(
                                    0,
                                    (n, p) => n + _badge(p),
                                  ),
                            onTap: () => setState(
                              () => _open = group == _open ? null : group,
                            ),
                          ),
                          if (group == _open) pages(section),
                        ] else
                          pages(section),
                    ],
                  ),
                ),
              ),
              // At the bottom, or after the rest when there is no room.
              SliverFillRemaining(
                hasScrollBody: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: edges + const EdgeInsets.only(top: 12, bottom: 14),
                    child: pages(sections.last),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.page,
    required this.current,
    required this.badge,
  });

  final PageDef page;
  final bool current;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final color = current ? tokens.onAccent : tokens.ink;
    return Pressable(
      onTap: () => openFromNavigation(context, page),
      selected: current,
      label: spokenPage(page, badge),
      minSize: 44,
      radius: tokens.r2,
      ringInside: true,
      builder: (context, active) => Framed(
        color: current ? tokens.accent : (active ? tokens.fill2 : null),
        radius: tokens.r2,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          spacing: 10,
          children: [
            Icon(page.icon, size: 20, color: color, applyTextScaling: true),
            Expanded(
              child: Text(
                page.title,
                style: body(context, size: 15.2, color: color),
              ),
            ),
            if (badge > 0) CountBadge(badge),
          ],
        ),
      ),
    );
  }
}

class _GroupButton extends StatelessWidget {
  const _GroupButton({
    required this.group,
    required this.open,
    required this.current,
    required this.badge,
    required this.onTap,
  });

  final NavGroup group;
  final bool open, current;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final color = current && !open ? tokens.ink : tokens.mute;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Pressable(
        onTap: onTap,
        expanded: open,
        minSize: 38,
        radius: tokens.r2,
        ringInside: true,
        builder: (context, active) => Framed(
          color: active ? tokens.fill2 : null,
          radius: tokens.r2,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Text(
                  group.title,
                  style: display(
                    context,
                    size: 13.1,
                    weight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              if (badge > 0) CountBadge(badge),
              Icon(
                open ? Icons.expand_more : Icons.chevron_right,
                size: 18,
                color: color,
                applyTextScaling: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
