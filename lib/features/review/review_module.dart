import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import '../calendar/day_plan.dart' show dayQueueProvider;
import 'review_page.dart';
import 'today_blocks.dart';
import 'when.dart' show count;

class ReviewModule extends FeatureModule {
  const ReviewModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'review',
      title: 'Review session',
      icon: Icons.replay_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  @override
  List<Notice> notices(Ref ref, Day day) {
    final queue = ref.watch(dayQueueProvider(day)).queue;
    final due = queue.dueCards.length + queue.dueTopics.length;
    if (due == 0) return const [];
    final windows = [
      for (final block in ref.watch(scheduleBlocksProvider))
        if (block.day == day.weekday && block.reviews == BlockReviews.window)
          block.hour,
    ];
    return [
      Notice(
        id: 'reviews $day',
        kind: NoticeKind.reviews,
        title: 'Reviews due',
        text: '${count(due, 'item')} to review today',
        at: day.at(windows.isEmpty ? 17 : windows.reduce(min)),
        until: day.addDays(1).at(0),
        pageId: 'review',
      ),
    ];
  }

  static Widget _page(BuildContext context) => const ReviewPage();

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(
      key: 'review',
      title: 'Review queue',
      builder: _review,
      defaultSize: BlockSize.large,
    ),
    BlockDef(key: 'recap', title: 'Review what you studied', builder: _recap),
  ];

  static Widget _review(BuildContext context) => const ReviewBlock();
  static Widget _recap(BuildContext context) => const RecapBlock();

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Start review session', query))
      const SearchHit.action(title: 'Start review session', pageId: 'review'),
  ];
}
