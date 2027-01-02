import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/undo.dart';
import '../../ui/ui.dart';
import 'focus_block.dart';
import 'session_dialog.dart';
import 'session_draft.dart';
import 'session_form.dart';

/// Logs study sessions and lists them.
class LogPage extends StatelessWidget {
  const LogPage({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageTop(title: 'Study log'),
      TwoCol(
        first: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [_NewSession(), FocusBlock()],
        ),
        second: _Sessions(),
      ),
    ],
  );
}

class _NewSession extends ConsumerStatefulWidget {
  const _NewSession();

  @override
  ConsumerState<_NewSession> createState() => _NewSessionState();
}

class _NewSessionState extends ConsumerState<_NewSession> {
  late final _draft = ref.read(sessionDraftProvider);
  bool _started = false;
  String? _message;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (argsOf<Topic>(context) case final topic?) _draft.pick(topic);
  }

  void _save() {
    if (_draft.problem case final problem?) {
      return setState(() => _message = problem);
    }
    try {
      final saved = _draft.save(
        ref.read(reposProvider),
        ref.read(clockProvider).now(),
      );
      final topic = ref.read(topicRepoProvider).get(saved.topicId);
      final of = topic == null ? 'a deleted topic' : '"${topic.name}"';
      _message = 'Saved ${full(saved.minutes)} min of $of.';
      _draft.clear();
    } catch (e) {
      _message = 'This could not be saved. $e';
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => Block(
    title: 'Log a session',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SessionForm(_draft),
        if (_message != null) Problem(_message!),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn('Save session', primary: true, onPressed: _save),
        ),
      ],
    ),
  );
}

/// Today's sessions, then the earlier ones.
class _Sessions extends ConsumerStatefulWidget {
  const _Sessions();

  @override
  ConsumerState<_Sessions> createState() => _SessionsState();
}

class _SessionsState extends ConsumerState<_Sessions> {
  static const _step = 10;

  int _earlierShown = _step;

  Future<void> _open(StudySession session) async {
    final deleted = await openSessionDialog(context, session);
    if (deleted == null || !mounted) return;
    final repo = ref.read(studySessionRepoProvider);
    showUndo(
      context,
      deleted.grade == null
          ? 'Deleted a session'
          : 'Deleted a session. The review it recorded stays.',
      () => repo.save(deleted, message: 'Restored a study session'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final sessions = ref.watch(studySessionsProvider);
    final topics = {for (final t in ref.watch(topicsProvider)) t.id: t.name};
    final settings = ref.watch(settingsProvider);
    final conflicted = {
      for (final conflict in ref.watch(conflictsProvider))
        if (conflict.type == StudySession.typeName) conflict.id,
    };
    final now = [
      for (final session in sessions)
        if (Day.of(session.at) == today) session,
    ];
    final earlier = [
      for (final session in sessions)
        if (Day.of(session.at) != today) session,
    ];

    Widget row(StudySession session, String when) => ListRow(
      key: ValueKey(session.id),
      text: topics[session.topicId] ?? 'Deleted topic',
      sub: [
        when,
        ?gradeNames[session.grade],
        if (conflicted.contains(session.id)) 'Notes changed on several devices',
      ].join(' · '),
      trailing: Text('${full(session.minutes)} min'),
      onTap: () => _open(session),
    );

    return Block(
      title: 'Today',
      trailing: Text(
        '${full(now.fold(0, (sum, session) => sum + session.minutes))} min',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (now.isEmpty) const Empty('No sessions yet today.'),
          for (final session in now)
            row(session, formatTime(session.at, time24: settings.time24)),
          if (earlier.isNotEmpty) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Semantics(header: true, child: const Text('Earlier')),
            ),
            for (final session in earlier.take(_earlierShown))
              row(
                session,
                formatShortDay(Day.of(session.at), settings.dateFormat),
              ),
            if (earlier.length > _earlierShown)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Btn(
                    'Show more',
                    small: true,
                    onPressed: () => setState(() => _earlierShown += _step),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
