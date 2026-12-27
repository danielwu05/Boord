import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'topic_material.dart';

/// Why a method cannot be used, with buttons for those that can.
class MethodProblem extends StatelessWidget {
  const MethodProblem({
    super.key,
    required this.text,
    required this.others,
    required this.onPick,
  });

  final String text;
  final List<ReviewMethod> others;
  final ValueChanged<ReviewMethod> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Semantics(liveRegion: true, child: Text('$text You can use this now:')),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final method in others)
            Btn(
              methodNames[method]!,
              primary: method == others.first,
              onPressed: () => onPick(method),
            ),
        ],
      ),
    ],
  );
}

/// The questions of a quiz, with or without their answers.
class PromptList extends StatelessWidget {
  const PromptList({super.key, required this.cards, required this.withAnswers});

  final List<Flashcard> cards;
  final bool withAnswers;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, card) in cards.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text('${i + 1}', style: body(context, color: tokens.mute)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      Text(card.front),
                      if (withAnswers)
                        Text(
                          card.back,
                          style: body(context, weight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Notes, newest study session first.
class NoteList extends ConsumerStatefulWidget {
  const NoteList(this.notes, {super.key});

  final List<Note> notes;

  @override
  ConsumerState<NoteList> createState() => _NoteListState();
}

class _NoteListState extends ConsumerState<NoteList> {
  int _shown = 5;

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final caption = body(
      context,
      size: 13.6,
      color: BorrdTheme.of(context).mute,
    );
    final hidden = widget.notes.length - _shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final (:day, :text) in widget.notes.take(_shown))
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 2,
            children: [
              Text(
                day == null
                    ? 'Topic notes'
                    : 'Study session, ${formatShortDay(day, order)} '
                          '${day.year}',
                style: caption,
              ),
              Text(text),
            ],
          ),
        if (hidden > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Show ${full(min(hidden, 10))} more',
              small: true,
              onPressed: () => setState(() => _shown += 10),
            ),
          ),
      ],
    );
  }
}

/// What the user wrote beside the notes, or below on a narrow window. Without
/// notes, the cards stand in for them.
class Comparison extends StatelessWidget {
  const Comparison({super.key, required this.written, required this.material});

  final String written;
  final TopicMaterial material;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    Widget part(String title, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(title, style: body(context, size: 13.6, color: tokens.mute)),
        child,
      ],
    );
    final own = part(
      'What you wrote',
      Framed(
        color: tokens.fill,
        borderColor: tokens.line,
        borderWidth: max(1, tokens.borderWidth),
        radius: tokens.r2,
        padding: const EdgeInsets.all(12),
        child: Text(written.isEmpty ? '(nothing written)' : written),
      ),
    );
    final notes = material.notes.isEmpty
        ? part(
            'Your cards',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PromptList(
                  cards: material.cards.take(20).toList(),
                  withAnswers: true,
                ),
                MoreLine(material.cards.length - 20),
              ],
            ),
          )
        : part('Your notes', NoteList(material.notes));
    return LayoutBuilder(
      builder: (context, constraints) {
        final em = MediaQuery.textScalerOf(context).scale(16);
        if (constraints.maxWidth < em * 29) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [own, notes],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(child: own),
            Expanded(child: notes),
          ],
        );
      },
    );
  }
}

/// True to keep the text, false to delete it, null to stay. Without [isStored],
/// the text cannot be kept for longer than the app is open.
Future<bool?> askAboutText(
  BuildContext context, {
  required bool isStored,
}) => showBorrdDialog<bool>(
  context,
  title: isStored ? 'Keep what you wrote?' : 'Leave this topic?',
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      Text(
        isStored
            ? 'This topic has no grade yet. You can keep your text and go on '
                  'with it later.'
            : 'This topic has no grade yet, and your text cannot be saved now. '
                  'If you leave, it is only there until you close the app.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn(
            isStored ? 'Keep it and leave' : 'Leave anyway',
            primary: true,
            onPressed: () => Navigator.pop(context, true),
          ),
          Btn('Delete it', onPressed: () => Navigator.pop(context, false)),
          Btn('Stay here', onPressed: () => Navigator.pop(context)),
        ],
      ),
    ],
  ),
);
