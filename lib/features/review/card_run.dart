import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../review/queue.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'card_done.dart';
import 'card_session.dart';
import 'controls.dart';
import 'due.dart';
import '../../shell/tags.dart';
import 'when.dart';

/// Reviews today's cards one by one, in place of the page that starts it.
class CardRun extends ConsumerStatefulWidget {
  const CardRun({
    super.key,
    this.sub,
    this.inScope,
    required this.backLabel,
    required this.onBack,
    this.after,
  });

  /// What is reviewed, such as the names of the decks.
  final String? sub;

  /// Which cards to review; null means all.
  final bool Function(Flashcard card)? inScope;

  final String backLabel;
  final VoidCallback onBack;

  /// A next step to offer at the end.
  final Widget? after;

  @override
  ConsumerState<CardRun> createState() => _CardRunState();
}

/// Longer than this, the user was away and not thinking.
const _longestAnswer = Duration(minutes: 5);

class _CardRunState extends ConsumerState<CardRun> with StepGuard {
  final _session = CardSession();

  CardStop? _shown;
  late DateTime _shownAt;

  /// Goes up with each step, so that the review keys take the focus again.
  int _step = 0;

  /// Whether the last step was a grade. The next card can have its answer
  /// shown already, and a second press must not grade it.
  bool _justGraded = false;

  /// Why the last grade was not saved.
  String? _problem;

  bool get _revealed => _shown?.isRevealed ?? false;

  DateTime get _now => ref.read(clockProvider).now();

  @override
  void initState() {
    super.initState();
    settle();
  }

  void _show(CardStop? stop) {
    _shown = stop;
    _problem = null;
    _shownAt = _now;
    _step++;
  }

  void _reveal([int? confidence]) {
    final stop = _shown;
    if (stop == null || stop.isRevealed) return;
    setState(() {
      stop.reveal(
        answerMs: answerTime(_shownAt, _now, _longestAnswer),
        confidence: confidence,
      );
      _step++;
      _justGraded = false;
    });
    settle();
  }

  void _grade(int grade) {
    final stop = _shown;
    if (!_revealed || stop == null || (settling && _justGraded)) return;
    final card = ref.read(cardsByIdProvider)[stop.cardId];
    if (card == null) return;
    final topic = ref.read(topicRepoProvider).get(card.topicId);
    try {
      ref
          .read(reviewRepoProvider)
          .save(
            Review(
              id: '',
              itemId: card.id,
              kind: ItemKind.card,
              grade: grade,
              at: _now,
              answerMs: stop.answerMs,
              confidence: stop.confidence,
              method: ReviewMethod.card,
            ),
            message:
                'Reviewed a card${topic == null ? '' : ' in "${topic.name}"'}: '
                '${gradeNames[grade]}',
          );
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    setState(() {
      _session.grade(grade);
      // Closed at once, so that nothing can grade this card a second time.
      _show(null);
      _justGraded = true;
    });
    settle();
  }

  void _move(void Function() move) {
    setState(() {
      move();
      _show(null);
    });
  }

  /// For taps. Keys need not wait: those that show the answer and those that
  /// grade differ, and [_grade] ignores the second press of the same one.
  VoidCallback _tap(VoidCallback action) => () {
    if (!settling) action();
  };

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(dueProvider);
    if (queue == null) return const SizedBox.shrink();
    final cards = ref.watch(cardsByIdProvider);
    final history = ref.watch(reviewHistoryProvider);
    final now = ref.watch(clockProvider).now();
    bool inScope(QueueItem item) =>
        widget.inScope == null || widget.inScope!(cards[item.itemId]!);
    final due = queue.dueCards.where(inScope).toList();
    final ready = [
      for (final item in due)
        if (isReady(item, history, now)) item.itemId,
    ];
    _session.update(ready, cards.containsKey);
    if (!identical(_session.current, _shown)) _show(_session.current);
    final card = cards[_shown?.cardId];

    return OnBack(
      onBack: widget.onBack,
      child: ReviewKeys(
        step: _step,
        onReveal: card == null || _revealed ? null : _reveal,
        onConfidence: card == null || _revealed ? null : _reveal,
        onGrade: _revealed ? _grade : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageTop(
              title: 'Review',
              sub: widget.sub,
              actions: [
                Btn(
                  widget.backLabel,
                  icon: Icons.arrow_back,
                  small: true,
                  onPressed: widget.onBack,
                ),
                Btn(
                  'Previous',
                  icon: Icons.chevron_left,
                  small: true,
                  onPressed: _session.canGoBack
                      ? () => _move(_session.back)
                      : null,
                ),
                Btn(
                  'Next',
                  icon: Icons.chevron_right,
                  small: true,
                  onPressed: _session.canGoOn(ready)
                      ? () => _move(_session.goOn)
                      : null,
                ),
              ],
            ),
            if (card != null)
              ..._cardParts(card, _session.total(ready), now)
            else
              CardsDone(
                waiting: [
                  for (final item in due)
                    if (!ready.contains(item.itemId)) item,
                ],
                dueElsewhere: queue.dueCards.length - due.length,
                postponed: queue.postponed
                    .where((i) => i.kind == ItemKind.card && inScope(i))
                    .length,
                inScope: widget.inScope,
                backLabel: widget.backLabel,
                onBack: widget.onBack,
                after: widget.after,
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _cardParts(Flashcard card, int total, DateTime now) {
    final tokens = BorrdTheme.of(context);
    final note = body(context, size: 13.6, color: tokens.mute);
    final tags = ref.watch(tagsProvider);
    final earlier = _shown!.grade;
    return [
      Text('Card ${full(_session.number)} of ${full(total)}', style: note),
      const SizedBox(height: 6),
      ProgressBar(_session.number / total, accent: true, label: 'Progress'),
      const SizedBox(height: 14),
      if (card.tags.any((id) => tags.byId(id) != null)) ...[
        TagChips(ids: card.tags, tags: tags),
        const SizedBox(height: 10),
      ],
      CardFace(front: card.front, back: _revealed ? card.back : null),
      const SizedBox(height: 12),
      if (earlier != null) ...[
        Text(
          'You graded this ${gradeNames[earlier]}. '
          'Grading it again adds another review.',
          style: note,
        ),
        const SizedBox(height: 12),
      ],
      if (_revealed) ...[
        GradeBar(
          next: ref
              .watch(reviewEngineProvider)
              .preview(
                ItemKind.card,
                ref
                    .watch(reviewHistoryProvider)
                    .reviewsOf(ItemKind.card, card.id),
                now,
              ),
          now: now,
          onGrade: (grade) => _tap(() => _grade(grade))(),
        ),
        if (_problem case final problem?) Problem(problem),
        const SizedBox(height: 12),
        Text(
          'Times under each grade are the next review the model would '
          'schedule.',
          style: note,
        ),
        const KeyHint('Keys: 1 to 4 for the grades.'),
      ] else ...[
        WideBtn('Show answer', onPressed: _tap(_reveal)),
        const SizedBox(height: 12),
        ConfidenceBar(onPick: (sure) => _tap(() => _reveal(sure))()),
        const KeyHint(
          'Keys: Space or Enter shows the answer. '
          'G, U, F or S says how sure you are.',
        ),
      ],
    ];
  }
}

/// A flashcard: its question and, once it is given, its answer.
class CardFace extends StatelessWidget {
  const CardFace({super.key, required this.front, this.back});

  final String front;
  final String? back;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    final style = display(context, size: phone ? 16.8 : 20.8);
    return Framed(
      color: tokens.card,
      borderColor: tokens.ink,
      borderWidth: 2,
      radius: tokens.r3,
      padding: EdgeInsets.all(phone ? 16 : 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 188),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            // The next question replaces it, and is read out then.
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(front, textAlign: TextAlign.center, style: style),
            ),
            if (back != null) ...[
              DashedLine(color: tokens.line),
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(back!, textAlign: TextAlign.center, style: style),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
