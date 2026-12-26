import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../ui/ui.dart';
import '../review/card_run.dart';
import 'card_editor.dart';
import 'deck_choice.dart';
import 'deck_view.dart';
import 'decks.dart';
import 'decks_block.dart';
import 'tags_block.dart';

/// Decks to choose from, one deck with its cards, or the review of the cards.
///
/// It opens a deck for a [Topic] as argument, and a card for a [Flashcard].
class CardsPage extends ConsumerStatefulWidget {
  const CardsPage({super.key});

  @override
  ConsumerState<CardsPage> createState() => _CardsPageState();
}

/// What is being reviewed: decks by id, and a tag their cards must have.
typedef _Scope = ({Set<String> decks, String? tagId, String name});

class _CardsPageState extends ConsumerState<CardsPage> {
  bool _started = false;
  String? _openDeck;
  String? _tagId;
  _Scope? _review;
  Flashcard? _deleted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (argsOf<Topic>(context) case final topic?) {
      if (ref.read(topicsProvider).byId(topic.id) != null) {
        _openDeck = topic.id;
      }
    }
    if (argsOf<Flashcard>(context) case final given?) {
      final card = ref.read(flashcardRepoProvider).get(given.id);
      if (card == null) return;
      _openDeck = _deckOf(card);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _edit(card: card);
      });
    }
  }

  String _deckOf(Flashcard card) =>
      ref.read(topicsProvider).byId(card.topicId) == null
      ? Deck.none
      : card.topicId;

  Future<void> _edit({Flashcard? card, String? topicId}) async {
    // The list may show a card that a sync has changed since.
    final newest = card == null
        ? null
        : ref.read(flashcardRepoProvider).get(card.id) ?? card;
    setState(() => _deleted = null);
    final deleted = await showCardEditor(
      context,
      card: newest,
      topicId: topicId,
    );
    if (deleted != null && mounted) setState(() => _deleted = deleted);
  }

  void _undo() {
    ref
        .read(flashcardRepoProvider)
        .save(_deleted!, message: 'Restored a deleted card');
    setState(() => _deleted = null);
  }

  void _startReview(Iterable<Deck> decks) {
    final picked = [
      for (final deck in decks)
        if (deck.due.isNotEmpty) deck,
    ];
    if (picked.isEmpty) return;
    final tag = _openDeck == null
        ? ref.read(tagsProvider).byId(_tagId)?.name
        : null;
    final others = picked.length - 1;
    setState(() {
      _deleted = null;
      _review = (
        decks: {for (final deck in picked) deck.id},
        tagId: _openDeck == null ? _tagId : null,
        name:
            '${picked.first.name}${others == 0 ? '' : ' + $others more'}'
            '${tag == null ? '' : ' · $tag'}',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_review case final scope?) {
      final topics = {for (final t in ref.watch(topicsProvider)) t.id};
      return CardRun(
        sub: scope.name,
        inScope: (card) =>
            scope.decks.contains(
              topics.contains(card.topicId) ? card.topicId : Deck.none,
            ) &&
            (scope.tagId == null || card.tags.contains(scope.tagId)),
        backLabel: _openDeck == null ? 'Decks' : 'Deck',
        onBack: () => setState(() => _review = null),
      );
    }

    final notice = _deleted == null ? null : _Deleted(onUndo: _undo);
    if (_openDeck != null) {
      for (final deck in ref.watch(decksProvider(null))) {
        if (deck.id != _openDeck) continue;
        return DeckView(
          key: ValueKey(deck.id),
          deck: deck,
          notice: notice,
          onBack: () => setState(() {
            _openDeck = null;
            _deleted = null;
          }),
          onAdd: () => _edit(topicId: deck.topic?.id),
          onEdit: (card) => _edit(card: card),
          onReview: () => _startReview([deck]),
        );
      }
      // Deleted meanwhile, or the last card without a topic is gone.
    }

    // A tag deleted elsewhere no longer filters.
    final tagId = ref.watch(tagsProvider).byId(_tagId)?.id;
    final leftOut = ref.watch(deckChoiceProvider);
    final decks = ref.watch(decksProvider(tagId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Flashcards',
          actions: [
            Btn('Add card', icon: Icons.add, primary: true, onPressed: _edit),
          ],
        ),
        ?notice,
        TagsBlock(
          selected: tagId,
          onSelect: (id) => setState(() => _tagId = id),
        ),
        const SizedBox(height: 16),
        DecksBlock(
          decks: decks,
          tagId: tagId,
          onOpen: (deck) => setState(() {
            _openDeck = deck.id;
            _deleted = null;
          }),
          onReview: () =>
              _startReview(decks.where((deck) => !leftOut.contains(deck.id))),
        ),
      ],
    );
  }
}

/// Says that a card was deleted, and brings it back.
class _Deleted extends StatelessWidget {
  const _Deleted({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Semantics(
      liveRegion: true,
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Card deleted.'),
          Btn('Undo', small: true, onPressed: onUndo),
        ],
      ),
    ),
  );
}
