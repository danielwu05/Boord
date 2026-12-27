import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/module.dart' show textMatches;
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'session_draft.dart';

/// The inputs of a session, for the page and for the dialog.
class SessionForm extends StatefulWidget {
  const SessionForm(this.draft, {super.key});

  final SessionDraft draft;

  @override
  State<SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends State<SessionForm> {
  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final recorded = draft.session?.grade;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TopicInput(draft),
        Field(
          label: 'Minutes',
          child: TextInput(
            controller: draft.minutes,
            hint: '45',
            keyboardType: TextInputType.number,
          ),
        ),
        if (draft.conflict != null)
          const _Note(
            'The notes were changed on several devices. All versions are '
            'below: keep what you want and save.',
          ),
        Field(
          label: 'Notes',
          child: TextInput(controller: draft.notes, maxLines: 4),
        ),
        if (recorded == null)
          Consumer(
            builder: (context, ref, _) {
              final topics = ref.watch(topicsProvider);
              return ListenableBuilder(
                listenable: draft.topic,
                builder: (context, _) => draft.isTopicGone(topics)
                    ? const SizedBox.shrink()
                    : _grade(draft),
              );
            },
          )
        else
          _Note(
            'Graded ${gradeNames[recorded]}. That review is already recorded '
            'and stays as it is, also when you change or delete this session.',
          ),
      ],
    );
  }

  Widget _grade(SessionDraft draft) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        label: 'How well do you remember it?',
        child: Seg<int?>(
          options: [
            (null, 'Not graded'),
            for (final MapEntry(:key, :value) in gradeNames.entries)
              (key, value),
          ],
          value: draft.grade,
          onChanged: (grade) => setState(() => draft.grade = grade),
        ),
      ),
      const _Note(
        'A grade also records a review of the topic. That review stays as '
        'it is, even if you change or delete the session later.',
      ),
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
    ),
  );
}

/// The name of the topic, with suggestions: the ones studied last, or those
/// that match what is typed. Any other name makes a new topic.
class TopicInput extends ConsumerWidget {
  const TopicInput(this.draft, {super.key});

  static const _shown = 5;

  final SessionDraft draft;

  List<Topic> _suggestions(List<Topic> topics, List<StudySession> sessions) {
    final typed = draft.topic.text.trim();
    if (typed.isNotEmpty) {
      return topics
          .where((topic) => textMatches(topic.name, typed))
          .take(_shown)
          .toList();
    }
    final recent = <Topic>{};
    for (final session in sessions.take(50)) {
      if (recent.length == _shown) break;
      if (topics.byId(session.topicId) case final topic?) recent.add(topic);
    }
    return {...recent, ...topics}.take(_shown).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(topicsProvider);
    final sessions = ref.watch(studySessionsProvider);
    final tokens = BorrdTheme.of(context);
    // Not during the build, which the field takes part in.
    WidgetsBinding.instance.addPostFrameCallback((_) => draft.follow(topics));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Topic',
          child: TextInput(
            controller: draft.topic,
            onChanged: (_) => draft.follow(topics),
            hint: draft.session == null
                ? 'What did you study?'
                : 'Deleted topic',
          ),
        ),
        ListenableBuilder(
          listenable: draft.topic,
          builder: (context, _) {
            if (draft.topicIn(topics) != null) return const SizedBox.shrink();
            if (draft.isPicked) {
              return const _Note(
                'This topic was deleted. The session stays with it. Change the '
                'name to choose another.',
              );
            }
            final name = draft.topic.text.trim();
            final suggestions = _suggestions(topics, sessions);
            if (name.isEmpty && suggestions.isEmpty) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (suggestions.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final topic in suggestions)
                          TagPill(topic.name, onTap: () => draft.pick(topic)),
                      ],
                    ),
                  if (name.isNotEmpty)
                    Text(
                      'Saving adds "$name" as a new topic.',
                      style: body(context, size: 13.6, color: tokens.mute),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Says why something was not saved.
class Problem extends StatelessWidget {
  const Problem(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      liveRegion: true,
      child: Text(text, style: body(context, weight: FontWeight.w700)),
    ),
  );
}
