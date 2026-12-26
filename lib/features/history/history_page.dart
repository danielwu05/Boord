import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/commit.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/page_top.dart';
import '../../shell/registry.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'commit_dialog.dart';
import 'diary_privacy.dart';
import 'history_feed.dart';
import 'history_kinds.dart';

/// Every change, newest first, by day.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  HistoryKind? _kind;
  late HistoryFeed _feed = HistoryFeed(ref.read(storeProvider));

  void _choose(HistoryKind? kind) {
    if (kind == _kind) return;
    final old = _feed;
    setState(() {
      _kind = kind;
      _feed = HistoryFeed(
        ref.read(storeProvider),
        types: kind?.types ?? const [],
      );
    });
    // Its list is still on screen until the next build.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(privateHiddenProvider);
    ref.listen(privateHiddenProvider, (_, locked) {
      if (locked && _kind == HistoryKind.diary) _choose(null);
    });
    final privacy = DiaryPrivacy(
      ref.watch(storeProvider),
      locked: locked,
      texts: ref.watch(settingsProvider.select((s) => s.diaryPreviews)),
    );
    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTop(
          title: 'History',
          sub: 'Every change, and a way back to earlier versions',
        ),
        Semantics(
          label: 'Show',
          container: true,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TagPill(
                'Everything',
                selected: _kind == null,
                onTap: () => _choose(null),
              ),
              for (final kind in HistoryKind.values)
                if (!locked || kind != HistoryKind.diary)
                  TagPill(
                    kind.label,
                    selected: _kind == kind,
                    onTap: () => _choose(kind),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
    return ListenableBuilder(
      key: ObjectKey(_feed),
      listenable: _feed,
      builder: (context, _) {
        final lines = _feed.lines;
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: pageEnd),
          itemCount: lines.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return top;
            if (i <= lines.length) {
              return switch (lines[i - 1]) {
                DayLine(:final day) => _DayTitle(day),
                CommitLine(:final commit) => _CommitRow(
                  commit,
                  privacy,
                  key: ValueKey(commit.id),
                ),
              };
            }
            if (lines.isEmpty) {
              return Empty(
                _kind == null
                    ? 'No changes yet. Everything you add, edit or delete '
                          'shows up here.'
                    : 'No changes of this kind yet.',
              );
            }
            return _feed.atEnd
                ? const SizedBox.shrink()
                : _More(_feed, key: ValueKey(lines.length));
          },
        );
      },
    );
  }
}

/// Reads the next page when the end of the list comes near.
class _More extends StatefulWidget {
  const _More(this.feed, {super.key});

  final HistoryFeed feed;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.feed.loadMore();
    });
  }

  @override
  Widget build(BuildContext context) => const Empty('Loading earlier changes');
}

class _DayTitle extends ConsumerWidget {
  const _DayTitle(this.day);

  final Day day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final date = formatLongDay(day, order);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Semantics(
        header: true,
        child: Text(switch (today.diff(day)) {
          0 => 'Today, $date',
          1 => 'Yesterday, $date',
          _ => day.year == today.year ? date : '$date ${day.year}',
        }, style: display(context, size: 16.8, weight: FontWeight.w700)),
      ),
    );
  }
}

class _CommitRow extends ConsumerWidget {
  const _CommitRow(this.commit, this.privacy, {super.key});

  final Commit commit;
  final DiaryPrivacy privacy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final elsewhere = commit.device != ref.watch(storeProvider).device;
    return ListRow(
      leading: Icon(
        HistoryKind.of(commit)?.icon ?? Icons.circle_outlined,
        size: 18,
        color: BorrdTheme.of(context).mute,
        applyTextScaling: true,
      ),
      text: privacy.title(commit),
      sub: elsewhere ? 'On another device' : null,
      trailing: Text(formatTime(commit.hlc.time, time24: time24)),
      onTap: () => showCommit(context, commit),
    );
  }
}
