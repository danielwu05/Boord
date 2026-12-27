import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../review/queue.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'due.dart';
import 'when.dart';

/// The end of a card review, or a pause until a card comes back.
class CardsDone extends ConsumerWidget {
  const CardsDone({
    super.key,
    required this.waiting,
    required this.dueElsewhere,
    required this.postponed,
    required this.inScope,
    required this.backLabel,
    required this.onBack,
    this.after,
  });

  /// Cards that come back later today.
  final List<QueueItem> waiting;

  /// Cards due today that are not part of this review, because of their deck or
  /// tags.
  final int dueElsewhere;
  final int postponed;
  final bool Function(Flashcard card)? inScope;

  final String backLabel;
  final VoidCallback onBack;
  final Widget? after;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (time24, dailyCap, order) = ref.watch(
      settingsProvider.select((s) => (s.time24, s.dailyCap, s.dateFormat)),
    );
    final today = ref.watch(todayProvider);
    final cards = ref.watch(cardsByIdProvider);
    final grades = _gradesToday(ref, cards);
    final reviews = grades.values.fold(0, (sum, n) => sum + n);
    final next = watchUpcoming(
      ref,
      ItemKind.card,
      [
        for (final card in cards.values)
          if (inScope?.call(card) ?? true) card.id,
      ],
      skip: {for (final item in waiting) item.itemId},
    );
    final lines = [
      if (waiting.isNotEmpty)
        waiting.length == 1
            ? '1 card comes back at ${_first(time24)}. '
                  'It appears here by itself.'
            : '${full(waiting.length)} cards come back, the first at '
                  '${_first(time24)}. They appear here by themselves.',
      if (postponed > 0) postponedText(postponed, 'card', dailyCap),
      if (next != null)
        'Next: ${count(next.count, 'card')} '
            '${dayText(next.day, today, order)}.',
      if (dueElsewhere > 0)
        '${count(dueElsewhere, 'card')} '
            '${dueElsewhere == 1 ? 'is' : 'are'} still due outside this review.',
    ];
    return Block(
      title: waiting.isNotEmpty
          ? 'Done for the moment'
          : (reviews > 0 ? 'Cards done for today' : 'No cards to review now'),
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            if (reviews > 0) ...[
              BigNumber(
                value: fmt(reviews),
                exact: full(reviews),
                label: 'card review${reviews == 1 ? '' : 's'} today',
                accent: true,
              ),
              Text(
                [
                  for (final MapEntry(key: grade, value: name)
                      in gradeNames.entries)
                    if (grades[grade] case final n?) '$name ${full(n)}',
                ].join(' · '),
                style: body(
                  context,
                  size: 13.6,
                  color: BorrdTheme.of(context).mute,
                ),
              ),
            ],
            for (final line in lines) Text(line),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ?after,
                Btn(backLabel, icon: Icons.arrow_back, onPressed: onBack),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _first(bool time24) => formatTime(
    waiting.map((i) => i.due!).reduce((a, b) => a.isBefore(b) ? a : b),
    time24: time24,
  );

  Map<int, int> _gradesToday(WidgetRef ref, Map<String, Flashcard> cards) {
    final start = ref.watch(todayProvider).at(0);
    final grades = <int, int>{};
    for (final review in ref.watch(reviewsProvider).reversed) {
      if (review.at.isBefore(start)) break;
      if (review.kind != ItemKind.card || !review.counts) continue;
      final card = cards[review.itemId];
      if (card == null || !(inScope?.call(card) ?? true)) continue;
      grades[review.grade] = (grades[review.grade] ?? 0) + 1;
    }
    return grades;
  }
}

/// What the daily limit does with [n] cards or topics.
String postponedText(int n, String noun, int dailyCap) =>
    '${count(n, noun)} ${n == 1 ? 'is' : 'are'} postponed to tomorrow by your '
    'limit of ${full(dailyCap)} reviews a day.';
