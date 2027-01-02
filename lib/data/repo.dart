import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../core/clock.dart';
import 'models.dart';
import 'models/model.dart' show sameJson;
import 'name_order.dart';
import 'record.dart';
import 'settings.dart';
import 'store.dart';

/// How records of one type become [T], and the order their lists come in.
class RecordType<T extends Model> {
  const RecordType(this.name, this.read, this._compare);

  final String name;

  /// Never throws.
  final T Function(Record) read;

  final int Function(T, T) _compare;

  /// Never 0 for two different items, so that the order is always the same.
  int compare(T a, T b) => _compare(a, b);
}

/// Every type of record. "Oldest" and "newest" without a date mean the order in
/// which the items were made, which their ids follow.
abstract final class RecordTypes {
  /// By due day, those without one last; then oldest first.
  static const task = RecordType<Task>(
    Task.typeName,
    Task.fromRecord,
    _compareTasks,
  );

  /// Oldest first.
  static const goal = RecordType<Goal>(
    Goal.typeName,
    Goal.fromRecord,
    _compareIds,
  );

  /// By day.
  static const exam = RecordType<Exam>(
    Exam.typeName,
    Exam.fromRecord,
    _compareExams,
  );

  /// By start.
  static const calEvent = RecordType<CalEvent>(
    CalEvent.typeName,
    CalEvent.fromRecord,
    _compareEvents,
  );

  /// Oldest first.
  static const calFeed = RecordType<CalFeed>(
    CalFeed.typeName,
    CalFeed.fromRecord,
    _compareIds,
  );

  /// By weekday from Monday, then hour.
  static const scheduleBlock = RecordType<ScheduleBlock>(
    ScheduleBlock.typeName,
    ScheduleBlock.fromRecord,
    _compareBlocks,
  );

  /// Newest day first.
  static const diary = RecordType<DiaryEntry>(
    DiaryEntry.typeName,
    DiaryEntry.fromRecord,
    _compareDiary,
  );

  /// By [Habit.order], then oldest first.
  static const habit = RecordType<Habit>(
    Habit.typeName,
    Habit.fromRecord,
    _compareHabits,
  );

  /// Oldest day first.
  static const habitCheck = RecordType<HabitCheck>(
    HabitCheck.typeName,
    HabitCheck.fromRecord,
    _compareChecks,
  );

  /// By name, ignoring case and accents.
  static const topic = RecordType<Topic>(
    Topic.typeName,
    Topic.fromRecord,
    _compareTopics,
  );

  /// Oldest first, which is also the order new cards are learned in.
  static const flashcard = RecordType<Flashcard>(
    Flashcard.typeName,
    Flashcard.fromRecord,
    _compareIds,
  );

  /// By name, ignoring case and accents.
  static const tag = RecordType<Tag>(
    Tag.typeName,
    Tag.fromRecord,
    _compareTags,
  );

  /// By time, oldest first.
  static const review = RecordType<Review>(
    Review.typeName,
    Review.fromRecord,
    _compareReviews,
  );

  /// By time, newest first.
  static const studySession = RecordType<StudySession>(
    StudySession.typeName,
    StudySession.fromRecord,
    _compareStudySessions,
  );

  /// Oldest first.
  static const inboxItem = RecordType<InboxItem>(
    InboxItem.typeName,
    InboxItem.fromRecord,
    _compareIds,
  );

  /// Monday first.
  static const gymDay = RecordType<GymDay>(
    GymDay.typeName,
    GymDay.fromRecord,
    _compareIds,
  );

  /// By time, newest first.
  static const gymSession = RecordType<GymSession>(
    GymSession.typeName,
    GymSession.fromRecord,
    _compareGymSessions,
  );

  /// By page id.
  static const pageLayout = RecordType<PageLayout>(
    PageLayout.typeName,
    PageLayout.fromRecord,
    _compareIds,
  );

  /// The one read last first, then those never read, by title.
  static const book = RecordType<Book>(
    Book.typeName,
    Book.fromRecord,
    _compareBooks,
  );

  /// By book, then in the order of its text.
  static const highlight = RecordType<Highlight>(
    Highlight.typeName,
    Highlight.fromRecord,
    _compareHighlights,
  );

  /// Oldest first.
  static const mailAccount = RecordType<MailAccount>(
    MailAccount.typeName,
    MailAccount.fromRecord,
    _compareIds,
  );

  /// The tags of emails.
  static const mailMark = RecordType<MailMark>(
    MailMark.typeName,
    MailMark.fromRecord,
    _compareIds,
  );

  /// At most one record, with the id [Settings.recordId].
  static const settings = RecordType<Settings>(
    Settings.typeName,
    Settings.fromRecord,
    _compareIds,
  );

  static const all = <RecordType>[
    task,
    goal,
    exam,
    calEvent,
    calFeed,
    scheduleBlock,
    diary,
    habit,
    habitCheck,
    topic,
    flashcard,
    tag,
    review,
    studySession,
    inboxItem,
    gymDay,
    gymSession,
    book,
    highlight,
    mailAccount,
    mailMark,
    pageLayout,
    settings,
  ];

  static final _byName = {for (final type in all) type.name: type};
}

int _compareIds(Model a, Model b) => a.id.compareTo(b.id);

int _then(int order, Model a, Model b) =>
    order != 0 ? order : _compareIds(a, b);

int _compareTasks(Task a, Task b) => _then(
  // '~' sorts after every day.
  (a.due?.key ?? '~').compareTo(b.due?.key ?? '~'),
  a,
  b,
);

int _compareExams(Exam a, Exam b) => _then(a.day.compareTo(b.day), a, b);

int _compareEvents(CalEvent a, CalEvent b) =>
    _then(a.start.compareTo(b.start), a, b);

int _compareBlocks(ScheduleBlock a, ScheduleBlock b) =>
    _then((a.day * 24 + a.hour).compareTo(b.day * 24 + b.hour), a, b);

int _compareDiary(DiaryEntry a, DiaryEntry b) =>
    _then(b.day.compareTo(a.day), a, b);

int _compareHabits(Habit a, Habit b) => _then(a.order.compareTo(b.order), a, b);

int _compareChecks(HabitCheck a, HabitCheck b) =>
    _then(a.day.compareTo(b.day), a, b);

int _compareTopics(Topic a, Topic b) =>
    _then(compareNames(a.name, b.name), a, b);

int _compareTags(Tag a, Tag b) => _then(compareNames(a.name, b.name), a, b);

int _compareReviews(Review a, Review b) => _then(a.at.compareTo(b.at), a, b);

int _compareStudySessions(StudySession a, StudySession b) =>
    _then(b.at.compareTo(a.at), a, b);

int _compareGymSessions(GymSession a, GymSession b) =>
    _then(b.at.compareTo(a.at), a, b);

int _compareBooks(Book a, Book b) => switch ((a.readAt, b.readAt)) {
  (final x?, final y?) => _then(y.compareTo(x), a, b),
  (null, null) => _then(compareNames(a.title, b.title), a, b),
  (null, _) => 1,
  (_, null) => -1,
};

int _compareHighlights(Highlight a, Highlight b) {
  final book = a.bookId.compareTo(b.bookId);
  return _then(book != 0 ? book : a.place.compareTo(b.place), a, b);
}

/// Reads and writes the items of one type. Reads always show what is stored
/// now.
class Repo<T extends Model> {
  Repo._(this._repos, this.type);

  final Repos _repos;
  final RecordType<T> type;

  /// Every item, in the order given at [RecordTypes].
  List<T> all() {
    final items = <T>[
      for (final record in _repos.store.all(type.name)) ?_read(record),
    ];
    return List.unmodifiable(items..sort(type.compare));
  }

  /// The item, or null when there is none, so ids that point to deleted items
  /// are safe to look up.
  T? get(String id) {
    final record = _repos.store.get(type.name, id);
    return record == null || record.deleted ? null : _read(record);
  }

  /// Stores [item] in a commit of its own; see [Batch.save]. Returns it with
  /// its id. [message] is shown in the history.
  T save(T item, {T? base, required String message}) =>
      _repos.commit(message, (batch) => batch.save(item, base: base));

  /// Deletes only this record, and does nothing if there is none. Items that
  /// point to it keep its id. Saving the item again brings it back.
  void delete(String id, {required String message}) =>
      _repos.commit(message, (batch) => batch._delete(type.name, id));

  /// Null for a record that cannot be [T], such as settings under another id
  /// than [Settings.recordId].
  T? _read(Record record) {
    final item = type.read(record);
    return item.id == record.id ? item : null;
  }
}

/// The changes that will become one commit. See [Repos.commit].
class Batch {
  Batch._(this._repos);

  final Repos _repos;
  final _changes = <Change>[];

  /// The records as they will be, for those changed so far.
  final _pending = <(String, String), Record>{};
  bool _open = true;

  /// Adds or changes [item] and returns it with its id. An empty id is replaced
  /// by a new one.
  ///
  /// Editors pass [base], the item as it was when they opened. Then only the
  /// fields that differ between the two are written, so what another device
  /// changed meanwhile in other fields is kept, and nothing is written when
  /// none differ. The returned item is the next base for an editor that stays
  /// open: it holds what the editor shows, not what others changed.
  ///
  /// A long text that changed meanwhile is kept too: it becomes a conflict with
  /// the one saved here. So pass [base] for new items as well, when their id is
  /// not empty, such as a day's diary entry.
  ///
  /// Without [base], every field that differs from the stored record is
  /// written. A stored value that this version of borrd cannot read is kept as
  /// long as [item] has the default for it.
  ///
  /// Reviews can be added but not changed: that throws [StateError].
  T save<T extends Model>(T item, {T? base}) {
    _checkOpen();
    final type = RecordTypes._byName[item.type];
    if (type == null) throw ArgumentError.value(item, 'item', 'Unknown type');
    if (item is Review && !item.counts) {
      throw ArgumentError.value(item, 'item', 'Needs a grade from 1 to 4');
    }

    if (base != null && base.id != item.id) {
      throw ArgumentError.value(base, 'base', 'Is another item');
    }

    var fields = item.toFields();
    if (item.id.isEmpty) {
      final id = _repos._newId();
      _set(type.name, id, fields);
      return type.read(Record(type: type.name, id: id, fields: fields)) as T;
    }

    final stored = _record(type.name, item.id);
    // An item that starts on two devices, such as a day's diary entry, merges
    // better when fields that were not filled in are not written.
    final before = stored?.fields ?? const <String, Object?>{};
    Map<String, Object?> shownWith(Map<String, Object?> changed) => type
        .read(
          Record(type: type.name, id: item.id, fields: {...before, ...changed}),
        )
        .toFields();

    final old = base?.toFields();
    var edited = const <String, Object?>{};
    if (old != null) {
      edited = {
        for (final MapEntry(:key, :value) in fields.entries)
          if (!sameJson(old[key], value)) key: value,
      };
      if (edited.isEmpty) return item;
      // A deleted item comes back as the editor shows it, not with what it held
      // before.
      if (stored == null || !stored.deleted) {
        fields = {...shownWith(const {}), ...edited};
      }
    }

    final changed = <String, Object?>{};
    while (true) {
      final shown = shownWith(changed);
      final differs = {
        for (final MapEntry(:key, :value) in fields.entries)
          if (!changed.containsKey(key) && !sameJson(shown[key], value))
            key: value,
      };
      if (differs.isEmpty) break;
      // Again, since the default for one field can depend on another.
      changed.addAll(differs);
    }
    if (item is Review &&
        stored != null &&
        (stored.deleted || changed.isNotEmpty)) {
      throw StateError('Reviews are never edited');
    }
    // Also when the user typed what is stored already: that still replaces the
    // text it was typed over, if that is one of several versions.
    edited.forEach((key, value) {
      if (before.containsKey(key) && sameJson(before[key], value)) {
        changed[key] = value;
      }
    });
    _set(
      type.name,
      item.id,
      changed,
      seen: {
        for (final key in changed.keys)
          if (old != null && old.containsKey(key)) key: old[key],
      },
    );
    return item;
  }

  /// Deletes only [item]; see [Repo.delete]. Throws [StateError] for reviews.
  void delete(Model item) => _delete(item.type, item.id);

  /// Ends [conflict] with [text], which may be one of its versions or a new
  /// text. Saving the item cannot do this when the user picks the text that it
  /// already shows, because then nothing changes. A version that arrived after
  /// [conflict] was read is kept, as a new conflict.
  void settle(FieldConflict conflict, String text) {
    _checkOpen();
    for (final version in conflict.versions) {
      _set(
        conflict.type,
        conflict.id,
        {conflict.field: text},
        seen: {conflict.field: version.value},
      );
    }
  }

  void _delete(String type, String id) {
    _checkOpen();
    if (type == Review.typeName) throw StateError('Reviews are never deleted');
    _changes.add(Change.delete(type, id));
    final fields = _record(type, id)?.fields;
    if (fields != null) {
      _pending[(type, id)] = Record(
        type: type,
        id: id,
        fields: fields,
        deleted: true,
      );
    }
  }

  void _set(
    String type,
    String id,
    Map<String, Object?> fields, {
    Map<String, Object?> seen = const {},
  }) {
    final before = _record(type, id)?.fields;
    // Without fields this still creates the record or brings it back.
    _changes.add(Change.set(type, id, fields, seen: seen));
    _pending[(type, id)] = Record(
      type: type,
      id: id,
      fields: {...?before, ...fields},
    );
  }

  Record? _record(String type, String id) =>
      _pending[(type, id)] ?? _repos.store.get(type, id);

  void _checkOpen() {
    if (!_open) throw StateError('This batch has already been committed');
  }
}

/// The way the app reads and writes its data.
class Repos {
  /// While [mustWait] gives true, watchers are told of writes in the next
  /// microtask instead of at once.
  Repos(this.store, {required this._clock, this._mustWait}) {
    _subscription = store.changes.listen(_onStoreChange);
  }

  final Store store;
  final Clock _clock;
  final bool Function()? _mustWait;
  late final StreamSubscription<Set<String>> _subscription;
  final _watchers = <String, List<void Function(Set<String>?)>>{};

  /// How many announcements of own writes are still to come, by their types.
  final _expected = <String, int>{};

  /// The watchers that failed and have not read everything since.
  final _behind = <void Function(Set<String>?)>{};

  /// The changed ids, by type, that the watchers have not been told of yet.
  final _untold = <String, Set<String>>{};
  int _lastIdTime = 0;

  Repo<T> of<T extends Model>(RecordType<T> type) => Repo._(this, type);

  /// Writes everything [build] does to the batch as one commit, and returns
  /// what [build] returns. Nothing is written if [build] throws, and no commit
  /// is made if nothing changed. [message] is shown in the history.
  ///
  /// Throws if the store cannot write, for example when the disk is full; then
  /// nothing has changed, and the user's input must be kept. An error in a
  /// watcher is only reported, since the data is stored by then.
  ///
  /// [build] must not be asynchronous.
  R commit<R>(String message, R Function(Batch batch) build) {
    final batch = Batch._(this);
    final R result;
    try {
      result = build(batch);
    } finally {
      batch._open = false;
    }
    if (result is Future) {
      result.ignore();
      throw ArgumentError.value(build, 'build', 'Must not be asynchronous');
    }
    final commit = store.commit(message, batch._changes);
    if (commit != null) {
      for (final op in commit.ops) {
        (_untold[op.type] ??= {}).add(op.id);
      }
      final key = _key({for (final op in commit.ops) op.type});
      _expected[key] = (_expected[key] ?? 0) + 1;
      if (_mustWait?.call() ?? false) {
        scheduleMicrotask(_tellOwn);
      } else {
        _tellOwn();
      }
    }
    return result;
  }

  /// Deletes a topic and all its cards in one commit.
  ///
  /// Its reviews and study sessions stay, since they are part of the past, and
  /// so do the other topics' `buildsOn` lists. Their ids then lead nowhere:
  /// [Repo.get] and [FindById.byId] give null for them.
  void deleteTopicWithCards(String topicId, {required String message}) =>
      commit(message, (batch) {
        batch._delete(Topic.typeName, topicId);
        for (final card in of(RecordTypes.flashcard).all()) {
          if (card.topicId == topicId) batch.delete(card);
        }
      });

  /// Calls [onChange] whenever records of [type] have changed: at once, with
  /// their ids, for writes made here, and soon after, with null, for others,
  /// such as a sync or a restore. Returns a function that stops it.
  ///
  /// If [onChange] throws, the error is reported and it is called once more,
  /// with null, in the next microtask. If that fails too, the next change gives
  /// null, since it has missed some.
  void Function() watch(String type, void Function(Set<String>? ids) onChange) {
    final watchers = _watchers[type] ??= [];
    watchers.add(onChange);
    return () {
      watchers.remove(onChange);
      _behind.remove(onChange);
    };
  }

  /// Does not close [store].
  void dispose() {
    _subscription.cancel();
    _watchers.clear();
  }

  /// The store announces own writes too, which the watchers already know of.
  /// Skipping the first ones with the same types is enough: if another write
  /// is among them, the last announcement still gets through.
  void _onStoreChange(Set<String> types) {
    final key = _key(types);
    final expected = _expected[key] ?? 0;
    if (expected > 0) {
      _expected[key] = expected - 1;
      return;
    }
    for (final type in types) {
      _tell(type, null);
    }
  }

  void _tellOwn() {
    final untold = {..._untold};
    _untold.clear();
    untold.forEach(_tell);
  }

  void _tell(String type, Set<String>? ids) {
    for (final watcher in [...?_watchers[type]]) {
      if (_succeeds(watcher, _behind.contains(watcher) ? null : ids)) {
        _behind.remove(watcher);
        continue;
      }
      _behind.add(watcher);
      scheduleMicrotask(() {
        if (!(_watchers[type]?.contains(watcher) ?? false)) return;
        if (_succeeds(watcher, null)) _behind.remove(watcher);
      });
    }
  }

  /// Whether [watcher] did not throw. Reports the error if it did.
  static bool _succeeds(void Function(Set<String>?) watcher, Set<String>? ids) {
    try {
      watcher(ids);
      return true;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'borrd',
          context: ErrorDescription('while showing stored changes'),
        ),
      );
      return false;
    }
  }

  static String _key(Iterable<String> types) =>
      (types.toList()..sort()).join('\n');

  /// Version 7 ids start with their time, so they sort by when they were made.
  /// Each gets its own millisecond to keep that true within one import.
  String _newId() {
    _lastIdTime = max(_clock.now().millisecondsSinceEpoch, _lastIdTime + 1);
    return const Uuid().v7(config: V7Options(_lastIdTime, null));
  }
}

extension FindById<T extends Model> on Iterable<T> {
  /// The item with [id], or null when there is none or [id] is null.
  T? byId(String? id) {
    for (final item in this) {
      if (item.id == id) return item;
    }
    return null;
  }
}
