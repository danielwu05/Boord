import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/module.dart';
import 'review_page.dart';
import 'today_blocks.dart';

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
