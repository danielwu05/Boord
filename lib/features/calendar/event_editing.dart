import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import 'event_draft.dart';

/// What became of an event in the editor.
sealed class EventChange {
  const EventChange(this.event);

  final CalEvent event;
}

class EventSaved extends EventChange {
  const EventSaved(super.event);
}

/// Saving [event] again brings it back.
class EventDeleted extends EventChange {
  const EventDeleted(super.event);
}

/// How the editor was finished: with [change], or null when nothing had to be
/// stored.
class EventDone {
  const EventDone(this.change);

  final EventChange? change;
}

/// An event in the editor. It outlives the dialog, so that nothing typed is
/// lost when the dialog opens again.
class EventEditing {
  EventEditing(
    this._repos,
    this._base, {
    required this.wasSaved,
    required bool time24,
  }) : conflict = _conflictOf(_repos, _base.id) {
    draft = EventDraft(
      _base,
      time24: time24,
      // All versions, for the user to keep what they want.
      notes: conflict?.versions
          .map((version) => version.value)
          .whereType<String>()
          .where((text) => text.trim().isNotEmpty)
          .join('\n\n'),
    );
  }

  /// From the store, since `conflictsProvider` may still have the old ones
  /// while a change is being announced.
  static FieldConflict? _conflictOf(Repos repos, String id) {
    if (id.isEmpty) return null;
    for (final one in repos.store.conflicts()) {
      if (one.type == CalEvent.typeName && one.id == id) return one;
    }
    return null;
  }

  final Repos _repos;
  final CalEvent _base;

  /// The versions of the notes, when they were changed on several devices.
  final FieldConflict? conflict;

  /// Whether the user has just saved, and is here again for the [conflict].
  final bool wasSaved;

  late final EventDraft draft;

  /// Why the last try to store it failed.
  String? failure;

  Repo<CalEvent> get _repo => _repos.of(RecordTypes.calEvent);

  /// Null, with a [failure], when it could not be stored. Only without a
  /// problem in the [draft].
  EventDone? save() {
    failure = null;
    final result = draft.result;
    final conflict = this.conflict;
    if (!draft.isNew && conflict == null && result == _base) {
      return const EventDone(null);
    }
    try {
      final saved = _repos.commit(
        '${draft.isNew ? 'Added' : 'Changed'} the event "${result.title}"',
        (batch) {
          if (draft.isNew) return batch.save(result);
          if (conflict != null) batch.settle(conflict, result.notes);
          return batch.save(result, base: _baseFor(result));
        },
      );
      // With what changed elsewhere meanwhile.
      return EventDone(EventSaved(_repo.get(saved.id) ?? saved));
    } catch (e) {
      failure = 'This could not be saved. $e';
      return null;
    }
  }

  CalEvent _baseFor(CalEvent result) {
    // The settled text is in the batch already.
    final base = conflict == null ? _base : _base.copyWith(notes: result.notes);
    if (result.start == base.start && result.end == base.end) return base;
    // The start and the end belong together: when one was edited, both replace
    // what is stored now, also when the event was moved elsewhere meanwhile.
    final newest = _repo.get(base.id);
    return base.copyWith(start: newest?.start, end: newest?.end);
  }

  /// Null, with a [failure], when it could not be deleted.
  EventDone? delete() {
    failure = null;
    try {
      final last = _repo.get(_base.id);
      if (last == null) return const EventDone(null);
      _repo.delete(last.id, message: 'Deleted the event "${last.title}"');
      return EventDone(EventDeleted(last));
    } catch (e) {
      failure = 'This could not be deleted. $e';
      return null;
    }
  }
}
