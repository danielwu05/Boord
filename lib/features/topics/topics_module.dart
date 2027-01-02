import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import 'map_page.dart';
import 'topic_dialogs.dart';
import 'topics_page.dart';

class TopicsModule extends FeatureModule {
  const TopicsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'topics',
      title: 'Topics',
      icon: Icons.topic_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
    PageDef(
      id: 'map',
      title: 'Topic map',
      icon: Icons.account_tree_outlined,
      group: NavGroup.study,
      builder: _map,
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) {
    final topics = query.isEmpty ? <Topic>[] : ref.watch(topicsProvider);
    SearchHit hit(Topic topic, [String? sub]) => SearchHit(
      kind: 'Topics',
      title: topic.name,
      sub: sub,
      pageId: 'topics',
      args: topic,
    );
    return [
      if (textMatches('New topic', query))
        const SearchHit.run(
          kind: SearchHit.actions,
          title: 'New topic',
          onOpen: createTopic,
        ),
      for (final topic in topics)
        if (textMatches(topic.name, query)) hit(topic),
      for (final topic in topics)
        if (!textMatches(topic.name, query) && textMatches(topic.notes, query))
          hit(topic, 'Found in its notes'),
    ];
  }

  static Widget _map(BuildContext context) => const TopicMapPage();
  static Widget _page(BuildContext context) => const TopicsPage();
}
