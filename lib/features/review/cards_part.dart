import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../review/queue.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'card_done.dart';
import 'controls.dart';
import 'due.dart';
import 'when.dart';

/// The minutes [n] cards are expected to take.
int cardMinutes(int n) => (n * reviewMinutes(ReviewMethod.card) - 1e-6).ceil();

/// The numbers above a list of cards due today.
class DueNumbers extends StatelessWidget {
  const DueNumbers({
    super.key,
    required this.due,
    required this.overdue,
    this.dueLabel = 'due',
  });

  final int due, overdue;
  final String dueLabel;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 28,
    runSpacing: 8,
    children: [
      BigNumber(
        value: fmt(due),
        exact: full(due),
        label: dueLabel,
        accent: true,
      ),
      BigNumber(value: fmt(overdue), exact: full(overdue), label: 'overdue'),
    ],
  );
}

/// The first half of the session.
class CardsPart extends ConsumerWidget {
  const CardsPart({super.key, required this.queue, required this.onStart});

  final ReviewQueue queue;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = queue.dueCards.length;
    final postponed = queue.postponed
        .where((item) => item.kind == ItemKind.card)
        .length;
    final hasCards = ref.watch(
      flashcardsProvider.select((cards) => cards.isNotEmpty),
    );
    final dailyCap = ref.watch(settingsProvider.select((s) => s.dailyCap));
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Block(
      title: 'Flashcards',
      trailing: due == 0
          ? null
          : Text('about ${minutesText(cardMinutes(due))}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (due > 0) ...[
            DueNumbers(
              due: due,
              dueLabel: due == 1 ? 'card due' : 'cards due',
              overdue: queue.overdue
                  .where((item) => item.kind == ItemKind.card)
                  .length,
            ),
            const SizedBox(height: 10),
            Text(
              'The quick part: see the question, show the answer, grade it.',
              style: quiet,
            ),
          ] else if (!hasCards)
            const Empty('No cards yet. Add your first one on Flashcards.')
          else ...[
            const Empty('No cards due today.'),
            const _NextCards(),
          ],
          if (postponed > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                postponedText(postponed, 'card', dailyCap),
                style: quiet,
              ),
            ),
          const SizedBox(height: 12),
          if (due > 0)
            WideBtn('Start cards', onPressed: onStart)
          else if (!hasCards)
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Open Flashcards',
                onPressed: () => goTo(context, 'cards'),
              ),
            ),
        ],
      ),
    );
  }
}

/// When cards are due after today.
class _NextCards extends ConsumerWidget {
  const _NextCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = watchUpcoming(
      ref,
      ItemKind.card,
      ref.watch(cardsByIdProvider).keys,
    );
    if (next == null) return const SizedBox.shrink();
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return Text(
      'Next: ${count(next.count, 'card')} '
      '${dayText(next.day, ref.watch(todayProvider), order)}.',
      style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
    );
  }
}
