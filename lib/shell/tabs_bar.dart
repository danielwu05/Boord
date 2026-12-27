import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/settings.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'module.dart';
import 'nav.dart';
import 'nav_sections.dart';
import 'problem.dart';
import 'registry.dart';

/// The navigation of narrow windows: the pages the user picked, and More.
class TabsBar extends ConsumerWidget {
  const TabsBar({super.key, required this.showBadges});

  final bool showBadges;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final current = ref.watch(currentPageProvider);
    int badge(PageDef page) =>
        showBadges ? ref.watch(badgeProvider(page.id)) : 0;
    final pinned = ref.watch(pinnedPagesProvider);
    final others = ref
        .watch(navSectionsProvider)
        .expand((section) => section.pages)
        .where((page) => !pinned.contains(page));
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxNavTextScale,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Tabs',
        child: Container(
          padding: MediaQuery.paddingOf(context).copyWith(top: 0),
          decoration: BoxDecoration(
            color: tokens.side,
            border: Border(
              top: BorderSide(
                color: tokens.line,
                width: max(1, tokens.borderWidth),
              ),
            ),
          ),
          child: Row(
            children: [
              for (final page in pinned)
                Expanded(
                  child: _Tab(
                    icon: page.icon,
                    text: page.title,
                    label: spokenPage(page, badge(page)),
                    current: page.id == current.id,
                    mark: badge(page) > 0 ? CountBadge(badge(page)) : null,
                    onTap: () => openFromNavigation(context, page),
                  ),
                ),
              Expanded(
                child: _Tab(
                  icon: Icons.more_horiz,
                  text: 'More',
                  label: 'More pages',
                  current: !pinned.contains(current),
                  mark: others.any((page) => badge(page) > 0)
                      ? Dot(color: tokens.accent, size: 9)
                      : null,
                  onTap: () => openMoreSheet(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.text,
    required this.label,
    required this.current,
    required this.mark,
    required this.onTap,
  });

  final IconData icon;
  final String text, label;
  final bool current;
  final Widget? mark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final color = current ? tokens.accent : tokens.ink;
    return Pressable(
      onTap: onTap,
      selected: current,
      label: label,
      minSize: 58,
      ringInside: true,
      builder: (context, active) => ColoredBox(
        color: active ? tokens.fill2 : const Color(0x00000000),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 22, color: color, applyTextScaling: true),
                  if (mark != null) Positioned(top: -5, left: 15, child: mark!),
                ],
              ),
              Text(
                text,
                textAlign: TextAlign.center,
                style: body(
                  context,
                  size: 11.5,
                  weight: current ? FontWeight.w700 : FontWeight.w400,
                  color: color,
                ).copyWith(height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the list of all pages, where the tab bar can be changed too.
Future<void> openMoreSheet(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'All pages',
  builder: (_) => const _More(),
);

class _More extends ConsumerStatefulWidget {
  const _More();

  @override
  ConsumerState<_More> createState() => _MoreState();
}

class _MoreState extends ConsumerState<_More> {
  bool _editing = false;
  String? _problem;

  void _pin(PageDef page, bool on) {
    final settings = ref.read(settingsProvider);
    final pinned = [for (final p in ref.read(pinnedPagesProvider)) p.id];
    // Pages that cannot be shown now go last, since only four are kept.
    final tabs = [
      ...pinned.where((id) => id != page.id),
      if (on) page.id,
      ...settings.tabs.where((id) => id != page.id && !pinned.contains(id)),
    ];
    String? problem;
    try {
      ref
          .read(settingsRepoProvider)
          .save(
            settings.copyWith(tabs: tabs),
            base: settings,
            message: 'Changed the tab bar',
          );
    } catch (e) {
      problem = 'The bar could not be saved, so it is as it was. $e';
    }
    setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final pinned = ref.watch(pinnedPagesProvider);
    final isFull = pinned.length >= Settings.maxTabs;
    final small = body(context, size: 13.6, color: tokens.mute);

    Widget row(PageDef page) {
      if (!_editing) return _PageRow(page);
      final on = pinned.contains(page);
      return CheckRow(
        value: on,
        text: page.title,
        trailing: on
            ? const Text('in bar')
            : (isFull ? const Text('bar is full') : null),
        onChanged: on || !isFull ? (on) => _pin(page, on) : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_editing)
              Text('Pick up to ${Settings.maxTabs} for the bar', style: small),
            Btn(
              _editing ? 'Done' : 'Edit bar',
              small: true,
              primary: _editing,
              onPressed: () => setState(() {
                _editing = !_editing;
                _problem = null;
              }),
            ),
          ],
        ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Problem(problem),
          ),
        for (final section in ref.watch(navSectionsProvider)) ...[
          if (section.group case final group?)
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 2),
              child: Semantics(
                header: true,
                child: Text(
                  group.title,
                  style: display(
                    context,
                    size: 12.8,
                    weight: FontWeight.w700,
                    color: tokens.mute,
                  ),
                ),
              ),
            )
          else
            const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final page in section.pages) row(page)],
          ),
        ],
        if (_editing)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'The bar always ends with More, so every page stays one tap '
              'away.',
              style: small,
            ),
          ),
      ],
    );
  }
}

class _PageRow extends ConsumerWidget {
  const _PageRow(this.page);

  final PageDef page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final badge = ref.watch(badgeProvider(page.id));
    final here = page.id == ref.watch(currentPageProvider).id;
    final color = here ? tokens.accent : tokens.ink;
    return Pressable(
      onTap: () => openFromNavigation(context, page),
      selected: here,
      label: spokenPage(page, badge),
      minSize: 48,
      radius: tokens.r2,
      ringInside: true,
      builder: (context, active) => Framed(
        color: active ? tokens.fill : null,
        radius: tokens.r2,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          spacing: 12,
          children: [
            Icon(page.icon, size: 22, color: color, applyTextScaling: true),
            Expanded(
              child: Text(
                page.title,
                style: body(
                  context,
                  weight: here ? FontWeight.w700 : FontWeight.w400,
                  color: color,
                ),
              ),
            ),
            if (badge > 0) CountBadge(badge),
          ],
        ),
      ),
    );
  }
}
