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
  HistoryFeed(this._store, {Iterable<String> types = const []})
    : types = types.toSet() {
    _changes = _store.changes.listen((_) => _refresh());
    _restart();
  }

  static const pageSize = 100;

  final Store _store;
  final Set<String> types;
  late final StreamSubscription<void> _changes;

  /// The commits read so far, in the order of [Store.history].
  var _commits = <Commit>[];
  final _ids = <String>{};
  var _lines = <HistoryLine>[];

  /// What the store held when it was last asked for new commits.
  late int _mark;
  bool _atEnd = false;

  List<HistoryLine> get lines => _lines;

  /// Whether the oldest commit has been read.
  bool get atEnd => _atEnd;

  void loadMore() {
    if (_atEnd) return;
    _read();
    notifyListeners();
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  void _restart() {
    _mark = _store.arrivals;
    _commits = [];
    _ids.clear();
    _read();
  }

  void _read() {
    final page = _store.historyPage(
      types: types,
      after: _commits.lastOrNull,
      limit: pageSize,
    );
    _atEnd = page.length < pageSize;
    // One that arrived a moment ago can have been read already.
    _put(page);
  }

  /// Puts what arrived in its place by time, which for changes from another
  /// device can be anywhere. What was read stays, so the list does not jump.
  void _refresh() {
    final arrived = _store.arrivedSince(
      _mark,
      types: types,
      limit: pageSize + 1,
    );
    if (arrived.length > pageSize) {
      _restart();
    } else {
      _mark = _store.arrivals;
      final oldest = _commits.lastOrNull;
      _put([
        for (final commit in arrived)
          // Older ones come with the pages that are still to be read.
          if (_atEnd || oldest == null || _order(commit, oldest) < 0) commit,
      ]);
    }
    // Also when nothing is new here: what arrived can change what may be shown
    // of the diary.
    notifyListeners();
  }

  void _put(List<Commit> commits) {
    final fresh = [
      for (final commit in commits)
        if (_ids.add(commit.id)) commit,
    ];
    _commits
      ..addAll(fresh)
      ..sort(_order);
    _lines = [];
    Day? day;
    for (final commit in _commits) {
      final its = Day.of(commit.hlc.time);
      if (its != day) _lines.add(DayLine(day = its));
      _lines.add(CommitLine(commit));
    }
  }

  /// The order of [Store.history].
  static int _order(Commit a, Commit b) {
    final order = b.hlc.compareTo(a.hlc);
    return order != 0 ? order : b.id.compareTo(a.id);
  }
}
