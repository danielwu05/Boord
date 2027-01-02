import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/clock.dart';
import '../core/day.dart';
import '../review/engine.dart';
import '../review/exams.dart';
import '../review/history.dart';
import '../review/queue.dart';
import 'models.dart';
import 'repo.dart';
import 'settings.dart';
import 'store.dart';

/// The open store. Whoever opens it overrides this and closes it at the end:
///
///     ProviderScope(overrides: [storeProvider.overrideWithValue(store)], …)
final storeProvider = Provider<Store>(
  (ref) => throw StateError('storeProvider needs an override'),
);

final clockProvider = Provider<Clock>((ref) => const SystemClock());

/// Writes several records in one commit; see [Repos.commit].
final reposProvider = Provider<Repos>((ref) {
  final repos = Repos(
    ref.watch(storeProvider),
    clock: ref.watch(clockProvider),
    mustWait: _isTreeBuilding,
  );
  ref.onDispose(repos.dispose);
  return repos;
});

/// Whether widgets are being built, moved or removed right now, when providers
/// must not change. Saves from `initState`, `deactivate` and `dispose` come at
/// such a time. The very first build is not part of a frame, but it allows
/// changes.
bool _isTreeBuilding() {
  try {
    return SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
  } on Error {
    return false; // Without a binding there are no widgets.
  }
}

// One list and one repository per model. The lists show a write as soon as the
// repository returns, and change only when a record of their own type did.
// Their order is given at [RecordTypes].

final tasksProvider = _list(RecordTypes.task);
final taskRepoProvider = _repo(RecordTypes.task);

final goalsProvider = _list(RecordTypes.goal);
final goalRepoProvider = _repo(RecordTypes.goal);

final examsProvider = _list(RecordTypes.exam);
final examRepoProvider = _repo(RecordTypes.exam);

final calEventsProvider = _list(RecordTypes.calEvent);
final calEventRepoProvider = _repo(RecordTypes.calEvent);

final calFeedsProvider = _list(RecordTypes.calFeed);
final calFeedRepoProvider = _repo(RecordTypes.calFeed);

final scheduleBlocksProvider = _list(RecordTypes.scheduleBlock);
final scheduleBlockRepoProvider = _repo(RecordTypes.scheduleBlock);

final diaryEntriesProvider = _list(RecordTypes.diary);
final diaryEntryRepoProvider = _repo(RecordTypes.diary);

final habitsProvider = _list(RecordTypes.habit);
final habitRepoProvider = _repo(RecordTypes.habit);

final habitChecksProvider = _list(RecordTypes.habitCheck);
final habitCheckRepoProvider = _repo(RecordTypes.habitCheck);

final topicsProvider = _list(RecordTypes.topic);
final topicRepoProvider = _repo(RecordTypes.topic);

final flashcardsProvider = _list(RecordTypes.flashcard);
final flashcardRepoProvider = _repo(RecordTypes.flashcard);

final tagsProvider = _list(RecordTypes.tag);
final tagRepoProvider = _repo(RecordTypes.tag);

/// For the reviews of one item, use [reviewHistoryProvider].
final reviewsProvider = _list(RecordTypes.review);

/// Adds reviews. Changing or deleting one throws [StateError].
final reviewRepoProvider = _repo(RecordTypes.review);

final studySessionsProvider = _list(RecordTypes.studySession);
final studySessionRepoProvider = _repo(RecordTypes.studySession);

final inboxItemsProvider = _list(RecordTypes.inboxItem);
final inboxItemRepoProvider = _repo(RecordTypes.inboxItem);

final gymDaysProvider = _list(RecordTypes.gymDay);
final gymDayRepoProvider = _repo(RecordTypes.gymDay);

final gymSessionsProvider = _list(RecordTypes.gymSession);
final gymSessionRepoProvider = _repo(RecordTypes.gymSession);

final booksProvider = _list(RecordTypes.book);
final bookRepoProvider = _repo(RecordTypes.book);

final highlightsProvider = _list(RecordTypes.highlight);
final highlightRepoProvider = _repo(RecordTypes.highlight);

final mailAccountsProvider = _list(RecordTypes.mailAccount);
final mailAccountRepoProvider = _repo(RecordTypes.mailAccount);

final mailMarksProvider = _list(RecordTypes.mailMark);
final mailMarkRepoProvider = _repo(RecordTypes.mailMark);

final pageLayoutsProvider = _list(RecordTypes.pageLayout);
final pageLayoutRepoProvider = _repo(RecordTypes.pageLayout);

final _settingsRecordsProvider = _list(RecordTypes.settings);

/// Save the result of [Settings.copyWith] here.
final settingsRepoProvider = _repo(RecordTypes.settings);

/// The settings, or the defaults on a new install. Use `select` to depend on
/// one setting only.
final settingsProvider = Provider<Settings>(
  (ref) =>
      ref.watch(_settingsRecordsProvider).byId(Settings.recordId) ??
      const Settings(),
);

/// The long texts that were changed on several devices at once. Show the
/// choice, then end it with [Batch.settle].
final conflictsProvider = Provider<List<FieldConflict>>((ref) {
  ref
    ..watch(diaryEntriesProvider)
    ..watch(topicsProvider)
    ..watch(calEventsProvider)
    ..watch(studySessionsProvider);
  return ref.watch(storeProvider).conflicts();
});

/// The local calendar day. It changes at midnight, and within a minute after
/// the clock or time zone was changed or the device slept.
///
/// Call `ref.read(todayProvider.notifier).recheck()` when the app resumes.
final todayProvider = NotifierProvider<Today, Day>(Today.new);

class Today extends Notifier<Day> {
  late Duration _offset;
  Timer? _timer;

  @override
  Day build() {
    final now = ref.watch(clockProvider).now();
    ref.onDispose(() => _timer?.cancel());
    _offset = now.toLocal().timeZoneOffset;
    final today = Day.of(now);
    _wait(now, today);
    return today;
  }

  /// Compares with the clock at once. Always tells listeners, also on the same
  /// day, so that everything that depends on the time is computed again.
  void recheck() => _check(always: true);

  void _check({bool always = false}) {
    final now = ref.read(clockProvider).now();
    final today = Day.of(now);
    // In another time zone the same day begins and ends at another time.
    final moved = now.toLocal().timeZoneOffset != _offset;
    _offset = now.toLocal().timeZoneOffset;
    _wait(now, today);
    if (today != state) {
      state = today;
    } else if (moved || always) {
      ref.notifyListeners();
    }
  }

  void _wait(DateTime now, Day today) {
    _timer?.cancel();
    _timer = _checkIn(today.addDays(1).at(0).difference(now), _check);
  }
}

/// Waits for [time], but at most a minute: timers stand still while the device
/// sleeps and do not notice when its clock is changed.
Timer _checkIn(Duration time, void Function() check) {
  const most = Duration(minutes: 1);
  // A timer drops the part below a millisecond, which could end too early.
  final wait = time + const Duration(milliseconds: 1);
  return Timer(wait < most ? wait : most, check);
}

/// The reviews of every card and topic, with the memory states computed from
/// them. One new review only replays the item it is about.
///
/// This is always the same object, so read from it in `build` and do not keep
/// what it returned.
final reviewHistoryProvider = NotifierProvider<_History, ReviewHistory>(
  _History.new,
);

class _History extends Notifier<ReviewHistory> {
  @override
  ReviewHistory build() {
    final repos = ref.watch(reposProvider);
    final repo = repos.of(RecordTypes.review);
    final history = ReviewHistory(repo.all());
    ref.onDispose(
      repos.watch(RecordTypes.review.name, (ids) {
        if (ids == null) {
          history.update(repo.all());
        } else {
          for (final id in ids) {
            if (repo.get(id) case final review?) history.add(review);
          }
        }
        ref.notifyListeners();
      }),
    );
    return history;
  }
}

/// Schedules for the user's target recall.
final reviewEngineProvider = Provider<ReviewEngine>(
  (ref) => ReviewEngine(
    targetRecall: ref.watch(settingsProvider.select((s) => s.targetRecall)),
  ),
);

/// When exam mode makes items due.
final examDuesProvider = Provider<ExamDues>((ref) {
  final exams = ref.watch(examsProvider);
  return ExamDues(
    engine: ref.watch(reviewEngineProvider),
    today: ref.watch(todayProvider),
    exams: exams,
    cards: exams.isEmpty ? const [] : ref.watch(flashcardsProvider),
  );
});

/// What to review today.
///
/// Cards that are being learned are in it before their time: show an item once
/// its `due` is null or not after `clockProvider`'s now. The queue is built
/// again at each such time, and at least every few minutes, since recall fades.
final reviewQueueProvider = Provider<ReviewQueue>((ref) {
  final clock = ref.watch(clockProvider);
  final (dailyCap, newPerDay) = ref.watch(
    settingsProvider.select((s) => (s.dailyCap, s.newPerDay)),
  );
  final today = ref.watch(todayProvider);
  final now = clock.now();
  final queue = buildQueue(
    engine: ref.watch(reviewEngineProvider),
    cards: ref.watch(flashcardsProvider),
    topics: ref.watch(topicsProvider),
    history: ref.watch(reviewHistoryProvider),
    now: now,
    today: today,
    dailyCap: dailyCap,
    newPerDay: newPerDay,
    exams: ref.watch(examDuesProvider),
  );

  var next = now.add(const Duration(minutes: 5));
  for (final item in [
    ...queue.dueCards,
    ...queue.dueTopics,
    ...queue.postponed,
  ]) {
    final due = item.due;
    if (due != null && due.isAfter(now) && due.isBefore(next)) next = due;
  }
  Timer? timer;
  void wait(DateTime from) {
    timer = _checkIn(next.difference(from), () {
      final time = clock.now();
      if (time.isBefore(next) && !time.isBefore(now)) {
        wait(time);
      } else {
        ref.invalidateSelf();
      }
    });
  }

  wait(now);
  ref.onDispose(() => timer?.cancel());
  return queue;
});

Provider<Repo<T>> _repo<T extends Model>(RecordType<T> type) =>
    Provider((ref) => ref.watch(reposProvider).of(type));

NotifierProvider<_Records<T>, List<T>> _list<T extends Model>(
  RecordType<T> type,
) => NotifierProvider(() => _Records(type));

class _Records<T extends Model> extends Notifier<List<T>> {
  _Records(this._type);

  final RecordType<T> _type;

  @override
  List<T> build() {
    final repos = ref.watch(reposProvider);
    final repo = repos.of(_type);
    ref.onDispose(
      repos.watch(_type.name, (ids) {
        state = ids == null ? repo.all() : _updated(state, repo, ids);
      }),
    );
    return repo.all();
  }

  /// Reads only the changed records again, since lists can be long.
  List<T> _updated(List<T> old, Repo<T> repo, Set<String> ids) {
    final items = [
      for (final item in old)
        if (!ids.contains(item.id)) item,
    ];
    for (final id in ids) {
      final item = repo.get(id);
      if (item == null) continue;
      var from = 0;
      var to = items.length;
      while (from < to) {
        final middle = (from + to) ~/ 2;
        if (_type.compare(items[middle], item) < 0) {
          from = middle + 1;
        } else {
          to = middle;
        }
      }
      items.insert(from, item);
    }
    return List.unmodifiable(items);
  }
}
