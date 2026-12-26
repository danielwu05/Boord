import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/day.dart';
import '../../data/commit.dart';
import '../../data/store.dart';

/// One line of the history: the start of a day, or a change.
sealed class HistoryLine {
  const HistoryLine();
}

final class DayLine extends HistoryLine {
  const DayLine(this.day);
  final Day day;
}

final class CommitLine extends HistoryLine {
  const CommitLine(this.commit);
  final Commit commit;
}

/// The commits that touched some types of records, newest first, read from the
/// store one page at a time because there can be very many.
class HistoryFeed extends ChangeNotifier {
  /// With no [types] it has every commit. Reads the first page.
  HistoryFeed(this._store, {this.types = const []}) {
    _changes = _store.changes.listen((_) => _refresh());
    _restart();
    _read();
  }

  static const pageSize = 100;

  final Store _store;
  final List<String> types;
  late final StreamSubscription<void> _changes;

  late List<_Source> _sources;
  final _commits = <Commit>[];
  final _ids = <String>{};
  final _lines = <HistoryLine>[];

  List<HistoryLine> get lines => _lines;

  /// Whether the oldest commit has been read.
  bool get atEnd => _sources.every((source) => source.atEnd);

  void loadMore() {
    final before = _commits.length;
    // After new commits arrived, a page can hold only known ones.
    while (!atEnd && _commits.length == before) {
      _read();
    }
    if (_commits.length > before) notifyListeners();
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  void _restart() {
    _sources = _newSources();
    _commits.clear();
    _ids.clear();
    _lines.clear();
  }

  List<_Source> _newSources() => [
    if (types.isEmpty) _Source(_store, null),
    for (final type in types) _Source(_store, type),
  ];

  void _read() {
    for (final commit in _page(_sources)) {
      if (_ids.add(commit.id)) _add(commit);
    }
  }

  void _add(Commit commit) {
    final day = Day.of(commit.hlc.time);
    if (_commits.isEmpty || Day.of(_commits.last.hlc.time) != day) {
      _lines.add(DayLine(day));
    }
    _commits.add(commit);
    _lines.add(CommitLine(commit));
  }

  /// Puts new commits on top. What was read stays, so the list does not jump.
  void _refresh() {
    final page = _page(_newSources());
    final known = page.indexWhere((commit) => _ids.contains(commit.id));
    if (known == 0) return;
    if (known < 0) {
      _restart();
      _read();
    } else {
      // The sources now find some commits a second time. Those are skipped.
      final commits = [...page.take(known), ..._commits];
      _ids.addAll(page.take(known).map((commit) => commit.id));
      _commits.clear();
      _lines.clear();
      commits.forEach(_add);
    }
    notifyListeners();
  }

  /// The next commits of all [sources] together. One that touched several
  /// types can be in it more than once.
  static List<Commit> _page(List<_Source> sources) {
    final page = <Commit>[];
    while (page.length < pageSize) {
      _Source? newest;
      for (final source in sources) {
        final commit = source.next;
        if (commit == null) continue;
        if (newest == null || _isNewer(commit, newest.next!)) newest = source;
      }
      if (newest == null) break;
      page.add(newest.take());
    }
    return page;
  }

  /// The order of [Store.history].
  static bool _isNewer(Commit a, Commit b) {
    final order = a.hlc.compareTo(b.hlc);
    return order != 0 ? order > 0 : a.id.compareTo(b.id) > 0;
  }
}

/// The commits that touched one type, or all for null.
class _Source {
  _Source(this._store, this._type);

  final Store _store;
  final String? _type;
  List<Commit> _buffer = const [];
  int _taken = 0, _offset = 0;
  bool _dry = false;

  /// Finding the commits of one type takes the store long however few are
  /// read, so then more are read at once.
  int get _size => HistoryFeed.pageSize * (_type == null ? 1 : 4);

  Commit? get next {
    if (_taken == _buffer.length && !_dry) {
      _buffer = _store.history(
        type: _type,
        limit: _size,
        offset: _offset,
      );
      _taken = 0;
      _offset += _buffer.length;
      _dry = _buffer.length < _size;
    }
    return _taken < _buffer.length ? _buffer[_taken] : null;
  }

  Commit take() => _buffer[_taken++];

  bool get atEnd => next == null;
}
