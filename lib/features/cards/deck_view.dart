import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../../shell/tags.dart';
import '../review/when.dart';
import 'decks.dart';

/// The cards of one deck, newest first.
class DeckView extends ConsumerStatefulWidget {
  const DeckView({
    super.key,
    required this.deck,
    required this.onBack,
    required this.onAdd,
    required this.onEdit,
    required this.onReview,
  });

  final Deck deck;
  final VoidCallback onBack, onAdd, onReview;
  final ValueChanged<Flashcard> onEdit;

  @override
  ConsumerState<DeckView> createState() => _DeckViewState();
}

class _DeckViewState extends ConsumerState<DeckView> {
  static const _page = 50;
  int _shown = _page;

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    final cards = deck.cards.reversed.take(_shown).toList();
    final hidden = deck.cards.length - cards.length;
    return OnBack(
      onBack: widget.onBack,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageTop(
            title: deck.name,
            sub: 'Deck · ${count(deck.cards.length, 'card')}',
            actions: [
              Btn('Decks', icon: Icons.arrow_back, onPressed: widget.onBack),
              if (deck.due.isNotEmpty)
                Btn(
                  'Review ${count(deck.due.length, 'card')}',
                  onPressed: widget.onReview,
                ),
              Btn(
                'Add card',
                icon: Icons.add,
                primary: true,
                onPressed: widget.onAdd,
              ),
            ],
          ),
          Block(
            title: 'Cards',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cards.isEmpty)
                  const Empty('No cards in this deck yet. Add the first one.'),
                for (final card in cards)
                  _CardLine(card: card, onTap: () => widget.onEdit(card)),
                if (hidden > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Btn(
                      'Show ${full(min(_page, hidden))} more of '
                      '${full(hidden)}',
                      onPressed: () => setState(() => _shown += _page),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardLine extends ConsumerWidget {
  const _CardLine({required this.card, required this.onTap});

  final Flashcard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref
        .watch(reviewHistoryProvider)
        .stateOf(
          ItemKind.card,
          card.id,
          ref.watch(reviewEngineProvider),
          ref.watch(clockProvider).now(),
        );
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final due = state == null
        ? null
        : Day.of(
            ref.watch(examDuesProvider).due(ItemKind.card, card.id, state),
          );
    final when = due == null
        ? 'new'
        : due.compareTo(today) < 0
        ? 'overdue'
        : 'due ${dayText(due, today, order)}';
    final tags = ref.watch(tagsProvider);
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    // The editor shows all of it.
    return ListRow(
      text: shortText(card.front),
      sub: shortText(card.back),
      onTap: onTap,
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OpensInFull(
              child: TagChips(ids: card.tags, tags: tags, most: phone ? 1 : 2),
            ),
            Text(
              when,
              style: body(
                context,
                size: 13.6,
                color: BorrdTheme.of(context).mute,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One paragraph that is short enough for a list.
String shortText(String text) {
  const most = 140;
  final line = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  final chars = line.characters;
  return chars.length <= most ? line : '${chars.take(most)}…';
}
