import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/app_message.dart';
import '../../shell/registry.dart';
import 'diary_drafts.dart';

/// [day] is the entry the note goes to, or went to when [added].
typedef NoteView = ({DraftStatus status, Day? day, bool added, int edition});

/// The text of the quick note on Today, until it is part of the diary.
///
/// It is kept on the device like other diary text, and added to the entry of
/// the day it was begun on: when the user presses Add, when they leave Today,
/// or, after a crash or a lock, once the diary is opened and no quick note is on
/// screen. Locking the diary removes the block too, but the note stays a draft
/// then, so that it is still there after unlocking.
final quickNoteProvider = NotifierProvider<QuickNote, NoteView>(QuickNote.new);

class QuickNote extends Notifier<NoteView> {
  static const journalKey = 'diary_note';

  late Store _store;
  String _text = '';
  Day? _day;
  int _blocks = 0, _edition = 0;
  Timer? _pause;
  String? _journal;
  bool _refusedExit = false;

  String get text => _text;

  @override
  NoteView build() {
    _store = ref.watch(storeProvider);
    _readJournal();
    final lifecycle = AppLifecycleListener(
      onInactive: _keep,
      onHide: _keep,
      onDetach: _keep,
      onExitRequested: () async {
        if (_keep() || _refusedExit) return AppExitResponse.exit;
        _refusedExit = true;
        ref.read(appMessageProvider.notifier).show(this, exitRefused);
        return AppExitResponse.cancel;
      },
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _pause?.cancel();
      _writeJournal();
    });
    if (_text.isNotEmpty) scheduleMicrotask(addIfLeft);
    return _view(DraftStatus.saved);
  }

  /// A block on screen shows the note, so it is not added by itself.
  void attach() => _blocks++;

  /// Safe to call while widgets are being removed.
  void detach() {
    _blocks--;
    _writeJournal();
    scheduleMicrotask(addIfLeft);
  }

  void type(String value) {
    if (value == _text) return;
    if (_text.trim().isEmpty) _day = ref.read(todayProvider);
    _text = value;
    _pause?.cancel();
    _pause = Timer(DiaryDrafts.keepAfter, _keep);
    state = _view(DraftStatus.waiting);
  }

  /// Adds the note to the diary. False when that failed; the note then stays.
  bool add() {
    _pause?.cancel();
    final day = _day;
    if (_text.trim().isEmpty || day == null) return true;
    final drafts = ref.read(diaryDraftsProvider.notifier);
    if (!drafts.append(day, _text.trimRight())) {
      state = _view(DraftStatus.failed);
      return false;
    }
    _text = '';
    _edition++;
    _writeJournal();
    state = _view(DraftStatus.saved, added: true);
    return true;
  }

  /// Adds a note that no block shows, unless the diary is locked.
  void addIfLeft() {
    if (ref.mounted && _blocks <= 0 && !ref.read(privateHiddenProvider)) add();
  }

  bool _keep() {
    _pause?.cancel();
    final kept = _writeJournal();
    state = _view(
      kept ? DraftStatus.saved : DraftStatus.failed,
      added: state.added && _text.isEmpty,
    );
    return kept;
  }

  NoteView _view(DraftStatus status, {bool added = false}) => (
    status: status,
    day: _text.isEmpty && !added ? null : _day,
    added: added,
    edition: _edition,
  );

  void _readJournal() {
    _journal = _store.deviceValue(journalKey);
    try {
      if (jsonDecode(_journal ?? '{}') case {
        'day': final String day,
        'text': final String note,
      }) {
        _day = Day.parse(day);
        _text = note;
      }
    } on FormatException {
      return;
    }
  }

  bool _writeJournal() {
    final written = _tryJournal();
    if (written) _allowExit();
    return written;
  }

  void _allowExit() {
    if (!_refusedExit) return;
    _refusedExit = false;
    // Not at once, since widgets may be being removed.
    scheduleMicrotask(() {
      if (ref.mounted && !_refusedExit) {
        ref.read(appMessageProvider.notifier).clear(this);
      }
    });
  }

  bool _tryJournal() {
    final json = _text.trim().isEmpty || _day == null
        ? null
        : jsonEncode({'day': _day!.key, 'text': _text});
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
