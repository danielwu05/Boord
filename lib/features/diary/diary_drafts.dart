import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../shell/format.dart';
import 'diary_text.dart';

/// Whether a text is safe on this device.
enum DraftStatus {
  saved,

  /// Typed less than a second ago.
  waiting,

  /// The last try to save it failed. It is tried again.
  failed,
}

/// What a widget needs to know about a day's text. [edition] grows each time
/// the text was changed by something other than typing.
typedef DraftView = ({DraftStatus status, int edition});

const _untouched = (status: DraftStatus.saved, edition: 0);

extension DraftViews on Map<Day, DraftView> {
  DraftView of(Day day) => this[day] ?? _untouched;

  List<Day> get failed => [
    for (final MapEntry(:key, :value) in entries)
      if (value.status == DraftStatus.failed) key,
  ];
}

/// The diary texts that are open or not yet in the history.
///
/// Typed text is kept in two steps, so that it is safe within a second without
/// adding a commit to the history for every pause:
///
/// 1. A second after typing stops it is written to the store's file, as a value
///    of this device. After a crash it is read from there.
/// 2. It becomes a commit when the user leaves the text, page or day, when the
///    app is hidden or closed, when another device changed the same entry, and
///    otherwise once every [DiaryDrafts.commitAfter].
///
/// Whoever shows an editor calls [DiaryDrafts.open], [DiaryDrafts.type] and
/// [DiaryDrafts.close]. The text lives here and not in the editor, so it
/// outlasts the page if saving fails.
final diaryDraftsProvider = NotifierProvider<DiaryDrafts, Map<Day, DraftView>>(
  DiaryDrafts.new,
);

class DiaryDrafts extends Notifier<Map<Day, DraftView>> {
  static const keepAfter = Duration(seconds: 1);
  static const commitAfter = Duration(minutes: 5);
  static const retryAfter = Duration(seconds: 10);

  /// The device value with the texts that are not committed yet.
  static const journalKey = 'diary_drafts';

  final _drafts = <Day, _Draft>{};
  late Store _store;
  Timer? _retry;
  String? _journal;
  bool _committing = false;
  bool _refusedExit = false;

  @override
  Map<Day, DraftView> build() {
    _store = ref.watch(storeProvider);
    _drafts.clear();
    _readJournal();
    final lifecycle = AppLifecycleListener(
      onInactive: _keepAll,
      onHide: commitAll,
      onPause: commitAll,
      onDetach: commitAll,
      onExitRequested: () async =>
          _mayExit() ? AppExitResponse.exit : AppExitResponse.cancel,
    );
    ref
      ..listen(diaryEntriesProvider, (_, _) => _entriesChanged())
      ..onDispose(() {
        lifecycle.dispose();
        _writeJournal();
        _retry?.cancel();
        for (final draft in _drafts.values) {
          draft.stopTimers();
        }
      });
    // What a crash left behind. Providers cannot change others while they are
    // built.
    if (_drafts.isNotEmpty) {
      scheduleMicrotask(() {
        if (ref.mounted) commitAll();
      });
    }
    return _views();
  }

  /// The text as the user last saw it, saved or not.
  String textOf(Day day) => _drafts[day]?.text ?? _stored(day);

  /// The text that the open one was typed over.
  String baseOf(Day day) => _drafts[day]?.base ?? _stored(day);

  /// The texts that differ from what is in the history.
  Map<Day, String> get uncommitted => {
    for (final MapEntry(key: day, value: draft) in _drafts.entries)
      if (draft.dirty) day: draft.text,
  };

  /// Starts an editor for [day] and returns its text.
  String open(Day day) {
    final draft = _drafts[day] ??= _Draft(_stored(day));
    draft.editors++;
    return draft.text;
  }

  /// Ends an editor. Safe to call while widgets are being removed: the text is
  /// on disk when this returns, and committed right after.
  void close(Day day) {
    _drafts[day]?.editors--;
    _writeJournal();
    scheduleMicrotask(() {
      if (ref.mounted) commit(day);
    });
  }

  /// Takes the text of an open editor after each change.
  void type(Day day, String text) {
    final draft = _drafts[day] ??= _Draft(_stored(day));
    if (text == draft.text) return;
    draft.pause?.cancel();
    draft
      ..text = text
      ..status = DraftStatus.waiting
      ..pause = Timer(keepAfter, _keepAll)
      ..commitBy ??= Timer(commitAfter, () => commit(day));
    _emit();
  }

  /// Adds [note] at the end of the entry, also while it is being written.
  /// False, with nothing changed, when it could not be saved.
  bool append(Day day, String note) {
    final draft = _drafts[day] ??= _Draft(_stored(day));
    final before = draft.text;
    draft
      ..text = appendText(before, note)
      ..edition += 1;
    // Text that is only in the journal is committed later.
    if (commit(day, message: 'Added a note to the diary') || _writeJournal()) {
      return true;
    }
    draft
      ..text = before
      ..edition += 1;
    if (!draft.dirty) draft.status = DraftStatus.saved;
    _forget(day);
    _emit();
    return false;
  }

  /// Puts the text of [day] in the history. False when that failed; the text
  /// is then still here and tried again.
  bool commit(Day day, {String message = 'Wrote in the diary'}) {
    final draft = _drafts[day];
    if (draft == null) return true;
    draft.stopTimers();
    if (draft.dirty) {
      // First the journal, in case the app ends during the commit.
      _writeJournal();
      final text = draft.text;
      final saved = _write(() {
        final entry = _entry(day);
        ref
            .read(diaryEntryRepoProvider)
            .save(
              entry.copyWith(text: text),
              base: entry.copyWith(text: draft.base),
              message: '$message for ${_name(day)}',
            );
      });
      if (!saved) {
        draft.status = DraftStatus.failed;
        _tryAgainLater();
        _emit();
        return false;
      }
      draft.base = text;
    }
    draft.status = DraftStatus.saved;
    _forget(day);
    _writeJournal();
    _emit();
    return true;
  }

  void commitAll() {
    for (final day in [..._drafts.keys]) {
      commit(day);
    }
  }

  /// Sets the mood of [day], or clears it. False when that failed.
  bool setMood(Day day, int? mood) => _write(() {
    final entry = _entry(day);
    ref
        .read(diaryEntryRepoProvider)
        .save(
          entry.copyWith(mood: mood),
          base: entry,
          message: mood == null
              ? 'Cleared the mood for ${_name(day)}'
              : 'Set the mood for ${_name(day)}',
        );
  });

  /// Ends the [conflict] that the user saw with [text]. False when that failed.
  /// What was typed meanwhile is committed first, so that the history has every
  /// version, and versions that the user has not seen stay.
  bool settle(
    Day day,
    FieldConflict conflict,
    String text, {
    required String message,
  }) {
    final mine = textOf(day);
    if (!commit(day)) return false;
    final seen = {
      mine,
      for (final version in conflict.versions) version.value ?? '',
    };
    final saved = _write(() {
      final now = conflictOf(day);
      ref.read(reposProvider).commit('$message for ${_name(day)}', (batch) {
        if (now == null) {
          final entry = _entry(day);
          batch.save(
            entry.copyWith(text: text),
            base: entry.copyWith(text: mine),
          );
        } else {
          batch.settle(
            FieldConflict(
              type: now.type,
              id: now.id,
              field: now.field,
              versions: [
                for (final version in now.versions)
                  if (seen.contains(version.value ?? '')) version,
              ],
            ),
            text,
          );
        }
      });
    });
    if (!saved) return false;
    final draft = _drafts[day];
    if (draft != null && draft.text != text) {
      draft
        ..base = text
        ..text = text
        ..edition += 1;
    }
    _emit();
    return true;
  }

  /// The versions of the text of [day], when there are several. From the store,
  /// since [conflictsProvider] may still have the old ones while a change is
  /// being announced.
  FieldConflict? conflictOf(Day day) {
    final id = DiaryEntry.idFor(day);
    for (final conflict in _store.conflicts()) {
      if (conflict.type == DiaryEntry.typeName && conflict.id == id) {
        return conflict;
      }
    }
    return null;
  }

  /// Follows changes that were not typed here, such as a sync or a restore.
  void _entriesChanged() {
    if (_committing) return;
    for (final MapEntry(key: day, value: draft) in [..._drafts.entries]) {
      final stored = _stored(day);
      if (draft.dirty) {
        // Writes the typed text beside the other one, as a conflict.
        if (stored != draft.base) {
          scheduleMicrotask(() {
            if (ref.mounted) commit(day);
          });
        }
      } else if (stored != draft.text && !_isVersion(day, draft.text)) {
        draft
          ..base = stored
          ..text = stored
          ..edition += 1;
      }
    }
    _emit();
  }

  bool _isVersion(Day day, String text) =>
      conflictOf(day)?.versions.any((v) => (v.value ?? '') == text) ?? false;

  DiaryEntry _entry(Day day) =>
      ref.read(diaryEntryRepoProvider).get(DiaryEntry.idFor(day)) ??
      DiaryEntry(day: day);

  String _stored(Day day) => _entry(day).text;

  String _name(Day day) =>
      '${formatLongDay(day, ref.read(settingsProvider).dateFormat)} '
      '${day.year}';

  bool _write(void Function() write) {
    _committing = true;
    try {
      write();
      return true;
    } catch (_) {
      return false;
    } finally {
      _committing = false;
    }
  }

  void _keepAll() {
    final kept = _writeJournal();
    for (final draft in _drafts.values) {
      draft.pause?.cancel();
      if (kept && draft.status == DraftStatus.waiting) {
        draft.status = DraftStatus.saved;
      } else if (!kept && draft.dirty) {
        draft.status = DraftStatus.failed;
      }
    }
    if (!kept) _tryAgainLater();
    _emit();
  }

  void _tryAgainLater() {
    _retry?.cancel();
    _retry = Timer(retryAfter, () {
      for (final MapEntry(key: day, value: draft) in [..._drafts.entries]) {
        if (draft.status == DraftStatus.failed) commit(day);
      }
    });
  }

  /// Closing the window is refused once when text would be lost, so that the
  /// message about it can be read. A save that works allows another refusal.
  bool _mayExit() {
    commitAll();
    if (_writeJournal() || _refusedExit) return true;
    _refusedExit = true;
    return false;
  }

  void _forget(Day day) {
    final draft = _drafts[day];
    if (draft != null && draft.editors <= 0 && !draft.dirty) {
      draft.stopTimers();
      _drafts.remove(day);
    }
  }

  Map<Day, DraftView> _views() => Map.unmodifiable({
    for (final MapEntry(key: day, value: draft) in _drafts.entries)
      day: (status: draft.status, edition: draft.edition),
  });

  void _emit() {
    final views = _views();
    if (!mapEquals(views, state)) state = views;
  }

  // The journal: texts by day that are not committed, each with the text it was
  // typed over, so that a conflict is still noticed after a restart.

  void _readJournal() {
    _journal = _store.deviceValue(journalKey);
    final Object? json;
    try {
      json = jsonDecode(_journal ?? '{}');
    } on FormatException {
      return;
    }
    if (json is! Map<String, Object?>) return;
    for (final MapEntry(:key, :value) in json.entries) {
      if (value case {'base': final String base, 'text': final String text}) {
        final Day day;
        try {
          day = Day.parse(key);
        } on FormatException {
          continue;
        }
        if (text != _stored(day)) _drafts[day] = _Draft(base)..text = text;
      }
    }
  }

  /// False when it could not be written.
  bool _writeJournal() {
    final written = _tryJournal();
    if (written) _refusedExit = false;
    return written;
  }

  bool _tryJournal() {
    final texts = {
      for (final MapEntry(key: day, value: draft) in _drafts.entries)
        if (draft.dirty) day.key: {'base': draft.base, 'text': draft.text},
    };
    final json = texts.isEmpty ? null : jsonEncode(texts);
    if (json == _journal) return true;
    try {
      _store.setDeviceValue(journalKey, json);
    } catch (_) {
      return false;
    }
    _journal = json;
    return true;
  }
}

class _Draft {
  _Draft(this.base) : text = base;

  /// The text as last loaded or committed.
  String base;
  String text;

  DraftStatus status = DraftStatus.saved;
  int edition = 0;
  int editors = 0;
  Timer? pause, commitBy;

  bool get dirty => text != base;

  void stopTimers() {
    pause?.cancel();
    commitBy?.cancel();
    pause = commitBy = null;
  }
}

/// Every day with a text or a mood, newest first, with texts as they were typed
/// last.
final diaryListProvider = Provider<List<DiaryEntry>>((ref) {
  ref.watch(diaryDraftsProvider);
  final typed = ref.read(diaryDraftsProvider.notifier).uncommitted;
  final entries = [
    for (final entry in ref.watch(diaryEntriesProvider))
      switch (typed.remove(entry.day)) {
        final text? => entry.copyWith(text: text),
        null => entry,
      },
  ];
  for (final MapEntry(key: day, value: text) in typed.entries) {
    entries.add(DiaryEntry(day: day, text: text));
  }
  if (typed.isNotEmpty) entries.sort(RecordTypes.diary.compare);
  return List.unmodifiable(
    entries.where((e) => e.mood != null || e.text.trim().isNotEmpty),
  );
});

/// The ids of the entries whose text has several versions.
final diaryConflictIdsProvider = Provider<Set<String>>(
  (ref) => {
    for (final conflict in ref.watch(conflictsProvider))
      if (conflict.type == DiaryEntry.typeName) conflict.id,
  },
);
