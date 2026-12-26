import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import '../review/due.dart';
import 'card_editor.dart';
import 'cards_page.dart';

class CardsModule extends FeatureModule {
  const CardsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'cards',
      title: 'Flashcards',
      icon: Icons.style_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  static Widget _page(BuildContext context) => const CardsPage();

  /// The cards due today.
  @override
  int badge(Ref ref, String pageId) =>
      ref.watch(dueProvider.select((queue) => queue?.dueCards.length ?? 0));

  static const _mostHits = 20;

  @override
  List<SearchHit> search(Ref ref, String query) {
    final action = textMatches('New flashcard', query);
    if (query.isEmpty) return [if (action) _newCard];
    final topics = {for (final t in ref.watch(topicsProvider)) t.id: t.name};
    final onFront = <Flashcard>[], onBack = <Flashcard>[];
    for (final card in ref.watch(flashcardsProvider)) {
      if (onFront.length == _mostHits) break;
      if (textMatches(card.front, query)) {
        onFront.add(card);
      } else if (onBack.length < _mostHits && textMatches(card.back, query)) {
        onBack.add(card);
      }
    }
    return [
      for (final card in [...onFront, ...onBack].take(_mostHits))
        SearchHit(
          kind: 'Flashcards',
          title: card.front,
          sub: topics[card.topicId],
          pageId: 'cards',
          args: card,
        ),
      if (action) _newCard,
    ];
  }

  static final _newCard = SearchHit.run(
    kind: SearchHit.actions,
    title: 'New flashcard',
    onOpen: showCardEditor,
  );
}
