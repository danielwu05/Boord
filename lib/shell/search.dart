import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart' show KeyUpEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'lock_controller.dart';
import 'lock_providers.dart';
import 'module.dart';
import 'nav.dart';
import 'nav_sections.dart';
import 'quick_capture.dart';
import 'registry.dart';
import 'sort_dialog.dart';
import 'text_match.dart' show findMatch;

/// Results under one heading. [total] counts those that are not listed too.
typedef HitGroup = ({String kind, List<SearchHit> hits, int total});

const _perGroup = 5;

/// What locking now is called, or null when nothing can be locked.
final _lockActionProvider = Provider.autoDispose<String?>((ref) {
  final lock = ref.watch(lockProvider)..addListener(ref.invalidateSelf);
  ref.onDispose(() => lock.removeListener(ref.invalidateSelf));
  if (!lock.hasPin || lock.isLocked) return null;
  return switch (lock.scope) {
    LockScope.app => 'Lock the app',
    LockScope.diary => 'Lock the diary',
  };
});

/// Everything search shows for a trimmed query, grouped by kind.
final searchGroupsProvider = Provider.autoDispose
    .family<List<HitGroup>, String>((ref, query) {
      final pages = query.isEmpty
          ? ref.watch(pinnedPagesProvider)
          : ref.watch(pagesProvider);
      final previews = ref.watch(
        settingsProvider.select((s) => s.diaryPreviews),
      );
      final hits = [
        for (final page in pages)
          if (textMatches(page.title, query))
            SearchHit(kind: 'Pages', title: page.title, pageId: page.id),
        if (textMatches('Quick capture', query))
          const SearchHit.run(
            kind: SearchHit.actions,
            title: 'Quick capture',
            onOpen: openQuickCapture,
          ),
        if (ref.watch(_lockActionProvider) case final title?
            when textMatches(title, query))
          SearchHit.run(
            kind: SearchHit.actions,
            title: title,
            onOpen: (context) => ProviderScope.containerOf(
              context,
              listen: false,
            ).read(lockProvider).lockNow(),
          ),
        ...ref.watch(searchProvider(query)),
        if (query.isNotEmpty)
          for (final item in ref.watch(inboxProvider))
            if (textMatches(item.text, query))
              SearchHit.run(
                kind: 'Inbox',
                title: item.kind == CaptureKind.diary && !previews
                    ? 'Diary note in the inbox'
                    : item.text,
                onOpen: (context) => openSortDialog(context, item),
              ),
      ];
      final groups = <String, List<SearchHit>>{};
      for (final hit in hits) {
        (groups[hit.kind] ??= []).add(hit);
      }
      return [
        for (final MapEntry(:key, :value) in groups.entries)
          (
            kind: key,
            hits: value.take(_perGroup).toList(),
            total: value.length,
          ),
      ];
    });

/// Opens search. [context] is what the chosen result is opened from, so it has
/// to outlive the dialog.
Future<void> openSearch(BuildContext context) async {
  final hit = await showBorrdDialog<SearchHit>(
    context,
    title: 'Search',
    builder: (_) => const _Search(),
  );
  if (hit == null || !context.mounted) return;
  if (hit.pageId case final page?) {
    goTo(context, page, args: hit.args);
  } else {
    hit.onOpen!(context);
  }
}

class _Search extends ConsumerStatefulWidget {
  const _Search();

  @override
  ConsumerState<_Search> createState() => _SearchState();
}

class _SearchState extends ConsumerState<_Search> {
  final _selectedKey = GlobalKey();
  final _focus = FocusNode();
  String _query = '';
  int _selected = 0;
  bool _done = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  List<SearchHit> get _hits => [
    for (final group in ref.read(searchGroupsProvider(_query))) ...group.hits,
  ];

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) {
      final last = _hits.length - 1;
      setState(() => _selected = (_selected + step).clamp(0, max(0, last)));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _selectedKey.currentContext;
        if (row == null) return;
        // Only the list, so that the search box stays where it is.
        Scrollable.of(row).position
            .ensureVisible(row.findRenderObject()!, alignment: 0.5);
      });
    }
    return KeyEventResult.handled;
  }

  void _open(SearchHit hit) {
    // A second Enter while this closes would close what is below it.
    if (_done) return;
    _done = true;
    Navigator.pop(context, hit);
  }

  void _submit() {
    final hits = _hits;
    if (hits.isEmpty) return _focus.requestFocus(); // Enter took it away.
    _open(hits[min(_selected, hits.length - 1)]);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final small = body(context, size: 13.6, color: tokens.mute);
    final media = MediaQuery.of(context);
    final free = media.size.height - media.viewInsets.bottom;
    final groups = ref.watch(searchGroupsProvider(_query));
    final count = groups.fold(0, (n, group) => n + group.hits.length);
    final selected = min(_selected, max(0, count - 1));
    var index = 0;

    Widget row(SearchHit hit) {
      final on = index++ == selected;
      return _HitRow(
        key: on ? _selectedKey : null,
        hit: hit,
        query: _query,
        selected: on,
        onTap: () => _open(hit),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: Semantics(
            label: 'Search everything',
            child: TextInput(
              focusNode: _focus,
              autofocus: true,
              hint: 'Pages, topics, cards, tasks…',
              onChanged: (text) => setState(() {
                _query = text.trim();
                _selected = 0;
              }),
              onSubmitted: (_) => _submit(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // Always as high, so that nothing jumps while typing.
        SizedBox(
          height: min(420, free * 0.52),
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (count == 0) Empty('Nothing matches “$_query”.'),
                for (final group in groups) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 2),
                    child: Semantics(
                      header: true,
                      child: Text(
                        group.total > group.hits.length
                            ? '${group.kind} · ${group.hits.length} of '
                                  '${full(group.total)}'
                            : group.kind,
                        style: body(
                          context,
                          size: 12,
                          weight: FontWeight.w700,
                          color: tokens.mute,
                        ),
                      ),
                    ),
                  ),
                  ...group.hits.map(row),
                ],
              ],
            ),
          ),
        ),
        if (!ScreenSize.of(context).isNarrow)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Open with', style: small),
                const _Key(text: 'Ctrl'),
                const _Key(text: 'K'),
                Text('or', style: small),
                const _Key(text: '/'),
                const SizedBox(width: 8),
                const _Key(icon: Icons.arrow_upward, label: 'Up'),
                const _Key(icon: Icons.arrow_downward, label: 'Down'),
                Text('to move', style: small),
                const SizedBox(width: 8),
                const _Key(text: 'Enter'),
                Text('to open', style: small),
              ],
            ),
          ),
      ],
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow({
    super.key,
    required this.hit,
    required this.query,
    required this.selected,
    required this.onTap,
  });

  final SearchHit hit;
  final String query;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final (text, match) = _excerpt(hit.title, query);
    return Pressable(
      onTap: onTap,
      selected: selected,
      minSize: 44,
      radius: tokens.r2,
      ringInside: true,
      builder: (context, active) => Framed(
        color: selected ? tokens.fill2 : (active ? tokens.fill : null),
        radius: tokens.r2,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              TextSpan(
                children: match == null
                    ? [TextSpan(text: text)]
                    : [
                        TextSpan(text: text.substring(0, match.start)),
                        TextSpan(
                          text: text.substring(match.start, match.end),
                          style: TextStyle(
                            backgroundColor: tokens.accentSoft,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(text: text.substring(match.end)),
                      ],
              ),
              style: body(context),
            ),
            if (hit.sub case final sub?)
              Text(sub, style: body(context, size: 13.6, color: tokens.mute)),
          ],
        ),
      ),
    );
  }
}

/// The part of a long text around the match, on one line.
(String, ({int start, int end})?) _excerpt(String text, String query) {
  const before = 40, most = 140;
  var shown = text.replaceAll(RegExp(r'\s'), ' ');
  final match = findMatch(shown, query);
  if (shown.length <= most) return (shown, match);
  final from = match == null || match.end < most
      ? 0
      : _edge(shown, max(0, match.start - before));
  final to = _edge(shown, min(shown.length, from + most));
  shown =
      '${from > 0 ? '…' : ''}${shown.substring(from, to)}'
      '${to < shown.length ? '…' : ''}';
  return (shown, findMatch(shown, query));
}

/// [at], or one earlier when that would split a character in two.
int _edge(String text, int at) =>
    at > 0 && at < text.length && (text.codeUnitAt(at) & 0xfc00) == 0xdc00
    ? at - 1
    : at;

class _Key extends StatelessWidget {
  const _Key({this.text, this.icon, this.label});

  final String? text, label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Framed(
      borderColor: tokens.line,
      radius: 5,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: icon != null
          ? Icon(
              icon,
              size: 14,
              color: tokens.mute,
              semanticLabel: label,
              applyTextScaling: true,
            )
          : Text(
              text!,
              style: body(
                context,
                size: 12.5,
                weight: FontWeight.w600,
                color: tokens.mute,
              ),
            ),
    );
  }
}
