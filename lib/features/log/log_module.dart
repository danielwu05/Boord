import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/module.dart';
import 'focus_block.dart';
import 'log_page.dart';
import 'log_today.dart';

class LogModule extends FeatureModule {
  const LogModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'log',
      title: 'Study log',
      icon: Icons.edit_note_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'study', title: 'Studied today', builder: _today),
    BlockDef(
      key: 'focus',
      title: 'Focus timer',
      builder: _focus,
      startsHidden: true,
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) {
    final topics = ref.watch(topicsProvider);
    return [
      if (textMatches('Log a session', query))
        const SearchHit.action(title: 'Log a session', pageId: 'log'),
      // A session is listed with its topic, or in the log if that is gone.
      if (query.isNotEmpty)
        for (final session in ref.watch(studySessionsProvider))
          if (textMatches(session.notes, query))
            if (topics.byId(session.topicId) case final topic?)
              SearchHit(
                kind: 'Study sessions',
                title: topic.name,
                sub: session.notes,
                pageId: 'topics',
                args: topic,
              )
            else
              SearchHit(
                kind: 'Study sessions',
                title: 'Deleted topic',
                sub: session.notes,
                pageId: 'log',
              ),
    ];
  }

  static Widget _page(BuildContext context) => const LogPage();
  static Widget _focus(BuildContext context) => const FocusBlock();
  static Widget _today(BuildContext context) => const StudyToday();
}
