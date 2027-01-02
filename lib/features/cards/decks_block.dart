import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../review/card_done.dart';
import '../review/cards_part.dart';
import '../review/controls.dart';
import '../review/due.dart';
import '../../shell/tags.dart';
import '../review/today_blocks.dart';
import '../review/when.dart';
import 'deck_choice.dart';
import 'decks.dart';

/// What is due today, and the decks to review it from.
class DecksBlock extends ConsumerStatefulWidget {
  const DecksBlock({
    super.key,
    required this.decks,
    required this.tagId,
    required this.onOpen,
    required this.onReview,
  });

  final List<Deck> decks;
  final String? tagId;
  final ValueChanged<Deck> onOpen;
  final VoidCallback onReview;

  @override
  ConsumerState<DecksBlock> createState() => _DecksBlockState();
}

class _DecksBlockState extends ConsumerState<DecksBlock> {
  static const _page = 50;
  int _shown = _page;

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(dueProvider);
    final leftOut = ref.watch(deckChoiceProvider);
    final cards = ref.watch(cardsByIdProvider);
    final decks = widget.decks;
    final tagId = widget.tagId;
    final tag = ref.watch(tagsProvider).byId(tagId);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);

    bool shown(String cardId) =>
        tagId == null || (cards[cardId]?.tags.contains(tagId) ?? false);
    final overdue = [
      for (final item in queue?.overdue ?? const [])
        if (item.kind == ItemKind.card && shown(item.itemId)) item,
    ].length;
    final postponed = [
      for (final item in queue?.postponed ?? const [])
        if (item.kind == ItemKind.card && shown(item.itemId)) item,
    ].length;
    final due = decks.fold(0, (sum, deck) => sum + deck.due.length);
    final withCards = decks.where((deck) => deck.cards.isNotEmpty);
    final picked = withCards.where((deck) => !leftOut.contains(deck.id));
    final pickedDue = picked.fold(0, (sum, deck) => sum + deck.due.length);
    final all = picked.length == withCards.length;
    final hidden = decks.length - _shown;

    return Block(
      title: 'Due today',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DueNumbers(due: due, overdue: overdue),
          if (postponed > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                postponedText(
                  postponed,
                  'card',
                  ref.watch(settingsProvider.select((s) => s.dailyCap)),
                ),
                style: quiet,
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  tag == null ? 'Decks' : 'Decks · ${tag.name}',
                  style: display(context, size: 16.8, weight: FontWeight.w700),
                ),
              ),
              if (withCards.isNotEmpty)
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      all
                          ? fmt(withCards.length)
                          : '${fmt(picked.length)} of '
                                '${fmt(withCards.length)}',
                      style: quiet,
                    ),
                    Btn(
                      all ? 'Clear' : 'Select all',
                      small: true,
                      onPressed: () => _choose(
                        all
                            ? leftOut.union({for (final d in withCards) d.id})
                            : leftOut.difference({
                                for (final d in withCards) d.id,
                              }),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (decks.isEmpty)
            Empty(
              tag == null
                  ? 'No decks yet. Decks appear when you add cards.'
                  : 'No decks with this tag yet.',
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final deck in decks.take(_shown)) _row(deck, leftOut),
            ],
          ),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Btn(
                'Show ${full(min(_page, hidden))} more of ${full(hidden)}',
                onPressed: () => setState(() => _shown += _page),
              ),
            ),
          if (queue != null && due == 0 && withCards.isNotEmpty)
            Empty('No cards due.${_next(withCards)}'),
          const SizedBox(height: 12),
          WideBtn(
            _label(due: due, picked: pickedDue, all: all),
            onPressed: pickedDue == 0 ? null : widget.onReview,
          ),
        ],
      ),
    );
  }

  void _choose(Set<String> leftOut) =>
      ref.read(deckChoiceProvider.notifier).leaveOut(leftOut);

  String _label({required int due, required int picked, required bool all}) {
    if (due == 0) return 'Start review';
    if (picked == 0) return 'Pick a deck with cards due';
    if (!all) return 'Review ${count(picked, 'card')}';
    final start = ref.watch(todayProvider).at(0);
    final begun = ref.watch(
      reviewsProvider.select(
        (reviews) => reviews.reversed
            .takeWhile((review) => !review.at.isBefore(start))
            .any((review) => review.kind == ItemKind.card),
      ),
    );
    return begun ? 'Continue review' : 'Start review';
  }

  String _next(Iterable<Deck> decks) {
    final next = watchUpcoming(ref, ItemKind.card, [
      for (final deck in decks)
        for (final card in deck.cards) card.id,
    ]);
    if (next == null) return '';
    final Day today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return ' Next review ${dayText(next.day, today, order)}.';
  }

  static String _due(Deck deck) => '${fmt(deck.due.length)} due';

  Widget _row(Deck deck, Set<String> leftOut) {
    final hasCards = deck.cards.isNotEmpty;
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    final tags = deck.tagIds.isEmpty
        ? null
        : TagChips(
            ids: deck.tagIds,
            tags: ref.watch(tagsProvider),
            most: phone ? 1 : 2,
          );
    return CheckRow(
      value: hasCards && !leftOut.contains(deck.id),
      text: deck.name,
      sub: hasCards ? count(deck.cards.length, 'card') : 'No cards yet',
      onChanged: hasCards
          ? (on) => _choose(
              on ? leftOut.difference({deck.id}) : {...leftOut, deck.id},
            )
          : null,
      onTap: () => widget.onOpen(deck),
      trailing: !hasCards
          ? null
          : Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Tags differ in width. They go on the side where they do not
                // move the bars: on phones these start a line of their own.
                if (!phone) ?tags,
                if (deck.topic != null) MasteryBar(topicId: deck.id),
                ColumnText(
                  _due(deck),
                  among: widget.decks.take(_shown).map(_due),
                  atEnd: true,
                ),
                if (phone) ?tags,
              ],
            ),
    );
  }
}
