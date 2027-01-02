import '../../data/calendar_files/ics.dart';
import '../../data/models.dart';
import '../../data/repeats.dart';
import '../../data/repo.dart';
import '../../shell/new_tag.dart';
import '../../shell/tags.dart';

/// What an import added.
typedef EventImport = ({List<CalEvent> added, List<Tag> tags, int skipped});

/// Adds the events of a file in one commit. Those that are in the calendar
/// already, with the same title at the same time, are skipped. The categories
/// of the file become tags with [ownTags].
EventImport importEvents(
  Repos repos,
  List<IcsEvent> events, {
  required List<String> tags,
  required bool ownTags,
  required String message,
}) => repos.commit(message, (batch) {
  (String, DateTime, DateTime) key(String title, DateTime a, DateTime b) =>
      (title.trim(), a.toUtc(), b.toUtc());
  final starts = [for (final event in events) event.start]..sort();
  final first = starts.firstOrNull ?? DateTime(0);
  final last = (starts.lastOrNull ?? first).add(const Duration(days: 1));
  final there = {
    for (final event in repos.of(RecordTypes.calEvent).all()) ...[
      key(event.title, event.start, event.end),
      // A file has each date of a repeating event.
      if (event.repeat != null && events.isNotEmpty)
        for (final date in datesOf(event, first, last))
          key(date.title, date.start, date.end),
    ],
  };
  final all = [...repos.of(RecordTypes.tag).all()];
  final made = <Tag>[];
  String tagOf(String name) {
    final short = name.length > longestTag
        ? name.substring(0, longestTag)
        : name;
    if (tagNamed(all, short) case final tag?) return tag.id;
    final tag = batch.save(Tag(id: '', name: short, color: nextTagColor(all)));
    all.add(tag);
    made.add(tag);
    return tag.id;
  }

  final added = <CalEvent>[];
  for (final event in events) {
    if (!there.add(key(event.title, event.start, event.end))) continue;
    added.add(
      batch.save(
        CalEvent(
          id: '',
          title: event.title,
          start: event.start,
          end: event.end,
          notes: event.notes,
          tags: {...tags, if (ownTags) ...event.tags.map(tagOf)}.toList(),
        ),
      ),
    );
  }
  return (added: added, tags: made, skipped: events.length - added.length);
});

/// Takes back an import. Events changed since stay, and so do their tags.
void undoEventImport(
  Repos repos,
  EventImport done, {
  required String message,
}) => repos.commit(message, (batch) {
  final gone = <String>{};
  for (final event in done.added) {
    if (repos.of(RecordTypes.calEvent).get(event.id) == event) {
      batch.delete(event);
      gone.add(event.id);
    }
  }
  final used = {
    for (final event in repos.of(RecordTypes.calEvent).all())
      if (!gone.contains(event.id)) ...event.tags,
    for (final card in repos.of(RecordTypes.flashcard).all()) ...card.tags,
    for (final block in repos.of(RecordTypes.scheduleBlock).all())
      ...block.tags,
    for (final feed in repos.of(RecordTypes.calFeed).all()) ...feed.tags,
  };
  for (final tag in done.tags) {
    if (!used.contains(tag.id)) batch.delete(tag);
  }
});
