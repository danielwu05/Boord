import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../shell/confirm.dart';
import '../../shell/unsaved.dart';
import '../../ui/ui.dart';
import 'session_draft.dart';
import 'session_form.dart';

/// Changes or deletes a session. Returns the session when it was deleted, as
/// it was just before.
Future<StudySession?> openSessionDialog(
  BuildContext context,
  StudySession session,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  FieldConflict? conflict;
  for (final one in container.read(conflictsProvider)) {
    if (one.type == StudySession.typeName && one.id == session.id) {
      conflict = one;
    }
  }
  final draft = SessionDraft.of(
    session,
    container.read(topicsProvider).byId(session.topicId),
    conflict: conflict,
  );
  final unwatch = watchUnsaved(context, () => draft.isChanged);
  bool? deleted;
  while (true) {
    deleted = await showBorrdDialog<bool>(
      context,
      title: 'Study session',
      builder: (_) => SessionEditor(draft),
    );
    if (deleted != null || !draft.isChanged || !context.mounted) break;
    final discard = await confirm(
      context,
      title: 'Discard your changes?',
      text: 'What you changed in this session is not saved yet.',
      action: 'Discard',
    );
    if (discard || !context.mounted) break;
  }
  unwatch();
  // The dialog still shows the text while it closes.
  Future.delayed(const Duration(seconds: 1), draft.dispose);
  return deleted == true ? draft.session : null;
}

/// What [openSessionDialog] shows. It closes with true when the session was
/// deleted, and with false when it was saved.
class SessionEditor extends ConsumerStatefulWidget {
  const SessionEditor(this.draft, {super.key});

  final SessionDraft draft;

  @override
  ConsumerState<SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends ConsumerState<SessionEditor> {
  String? _problem;

  void _save() {
    final draft = widget.draft;
    if (draft.problem case final problem?) {
      return setState(() => _problem = problem);
    }
    try {
      if (draft.session case final session?
          when ref.read(studySessionRepoProvider).get(session.id) == null) {
        return setState(
          () => _problem =
              'This session was deleted, so it was not saved. What you typed '
              'is still here.',
        );
      }
      draft.save(ref.read(reposProvider), ref.read(clockProvider).now());
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    Navigator.pop(context, false);
  }

  void _delete() {
    final draft = widget.draft;
    var deleted = false;
    try {
      final repo = ref.read(studySessionRepoProvider);
      if (repo.get(draft.session!.id) case final newest?) {
        repo.delete(newest.id, message: 'Deleted a study session');
        draft.session = newest;
        deleted = true;
      }
    } catch (e) {
      return setState(() => _problem = 'This could not be deleted. $e');
    }
    Navigator.pop(context, deleted);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SessionForm(widget.draft),
      if (_problem != null) Problem(_problem!),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn('Save changes', primary: true, onPressed: _save),
          Btn('Delete session', onPressed: _delete),
        ],
      ),
    ],
  );
}
