import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../shell/new_tag.dart';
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

/// One date of the repeating [event] was deleted. [event] is as it was before.
class DateDeleted extends EventChange {
  const DateDeleted(super.event, this.day);

  final Day day;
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
    this.onlyDay,
  }) : conflict = onlyDay == null ? _conflictOf(_repos, _base.id) : null {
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

  /// The day to change of a repeating event, whose other dates stay. [_base] is
  /// that date alone, and becomes an event of its own.
  final Day? onlyDay;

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
    if (!draft.isNew &&
        conflict == null &&
        draft.newTag.trim().isEmpty &&
        result == _base) {
      return const EventDone(null);
    }
    try {
      final saved = _repos.commit(
        '${draft.isNew ? 'Added' : 'Changed'} the event "${result.title}"',
        (batch) {
          final event = _withNewTag(result, batch);
          if (onlyDay case final day?) {
            _skip(batch, day);
            return batch.save(
              CalEvent(
                id: '',
                title: event.title,
                start: event.start,
                end: event.end,
                notes: event.notes,
                tags: event.tags,
              ),
            );
          }
          if (draft.isNew) return batch.save(event);
          if (conflict != null) batch.settle(conflict, event.notes);
          return batch.save(event, base: _baseFor(event));
        },
      );
      // With what changed elsewhere meanwhile.
      return EventDone(EventSaved(_repo.get(saved.id) ?? saved));
    } catch (e) {
      failure = 'This could not be saved. $e';
      return null;
    }
  }

  void _skip(Batch batch, Day day) {
    final series = _repo.get(_base.id);
    if (series == null || series.skipped.contains(day)) return;
    batch.save(
      series.copyWith(skipped: [...series.skipped, day]),
      base: series,
    );
  }

  /// With the tag whose name was typed but not added yet.
  CalEvent _withNewTag(CalEvent event, Batch batch) {
    final name = draft.newTag.trim();
    if (name.isEmpty) return event;
    final all = _repos.of(RecordTypes.tag).all();
    final tag = typedTag(batch, all, name, draft.newTagColor);
    return event.copyWith(tags: {...event.tags, tag.id}.toList());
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
      if (onlyDay case final day?) {
        _repos.commit(
          'Deleted one date of the event "${last.title}"',
          (batch) => _skip(batch, day),
        );
        return EventDone(DateDeleted(last, day));
      }
      _repo.delete(last.id, message: 'Deleted the event "${last.title}"');
      return EventDone(EventDeleted(last));
    } catch (e) {
      failure = 'This could not be deleted. $e';
      return null;
    }
  }
}
