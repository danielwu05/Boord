import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/common.dart' show SqliteException;

import 'commit.dart';
import 'store.dart';

// A backup is UTF-8 text with one item per line:
//
//     borrd backup 1
//     {"device":…,"hlc":…,"id":…,"message":…,"ops":…,"parents":…}
//     …one commit per line, oldest first
//     sha256 <checksum of every byte before this line, in hex>
//
// Later formats must keep the first line, so that this version can tell that a
// file is from a newer one. The device id and the app lock are in no commit, so
// they never get in here.

/// What the file extension of a backup is, without the dot.
const backupExtension = 'borrd';

/// What every backup begins with, so that other files are known at once.
final List<int> backupStart = ascii.encode(_magic);

const _format = 1;
const _magic = 'borrd backup ';
const _seal = 'sha256 ';
const _newline = 0x0a;

/// Told how much is done, from 0 to 1.
typedef BackupProgress = void Function(double done);

/// Why a file was refused. In every case but [stopped] nothing was changed.
enum BackupProblem {
  /// Not made by borrd's backup.
  foreign,

  /// Made by a later version of borrd.
  newer,

  /// The end is missing.
  cutShort,

  /// The content is not what was saved.
  damaged,

  /// The database refused a write, for example because the disk is full. What
  /// was added until then stays, and restoring again adds the rest.
  stopped,
}

class BackupResult {
  const BackupResult._({
    this.problem,
    this.added = 0,
    this.known = 0,
    this.cause,
  });

  /// The error behind [BackupProblem.stopped].
  final Object? cause;

  /// Null when everything in the file is now in the store.
  final BackupProblem? problem;

  /// How many commits were new here.
  final int added;

  /// How many commits of the file were already here.
  final int known;

  bool get ok => problem == null;

  /// Why it failed, ready to show. Empty on success.
  String get message => switch (problem) {
    null => '',
    BackupProblem.foreign => 'This is not a borrd backup. Nothing was changed.',
    BackupProblem.newer =>
      'This backup was made by a newer version of borrd. Update borrd on this '
          'device, then restore it. Nothing was changed.',
    BackupProblem.cutShort =>
      'This backup is cut short: its end is missing. It may not have been '
          'copied completely. Nothing was changed.',
    BackupProblem.damaged =>
      'This backup is damaged or was edited, so it cannot be trusted. Nothing '
          'was changed.',
    BackupProblem.stopped when added == 0 =>
      'borrd could not write to its database. Nothing was changed. $_reason '
          'You can try again.',
    BackupProblem.stopped =>
      'borrd could not write everything to its database. What was restored so '
          'far is kept, and nothing was lost. $_reason You can restore the '
          'same file again to add the rest.',
  };

  /// Never a whole [SqliteException]: that quotes what was being written.
  String get _reason => switch (cause) {
    SqliteException(resultCode: 13) =>
      'The device has no free space left. Free some first.',
    SqliteException(:final message) => 'The reason given: $message.',
    FormatException(:final message) => 'The reason given: $message.',
    StateError(:final message) => 'The reason given: $message.',
    _ => 'The reason is not known.',
  };
}

class BackupException implements Exception {
  const BackupException(this.message, [this.cause]);

  /// A sentence that can be shown to the user.
  final String message;
  final Object? cause;

  @override
  String toString() => 'BackupException: $message ($cause)';
}

/// The whole history as one file, for [restoreBackup].
///
/// It works in short steps, so the interface stays usable. The finished file is
/// checked in the same way as before a restore. Throws a [BackupException] when
/// the stored history cannot be read or does not pass that check.
Future<Uint8List> exportBackup(
  Store store, {
  BackupProgress? onProgress,
}) async {
  try {
    final total = _count(store);
    final pages = <Uint8List>[];
    final seen = <String>{};
    final pace = _Pace(100);
    for (var offset = 0; ; offset += pace.last) {
      // Newest first. A commit written meanwhile moves the others back, so some
      // may come twice, but none is skipped.
      final page = store.history(limit: pace.next(), offset: offset);
      if (page.isEmpty) break;
      final text = StringBuffer();
      for (final commit in page.reversed) {
        if (seen.add(commit.id)) text.writeln(canonicalJson(commit.toJson()));
      }
      pages.add(utf8.encode(text.toString()));
      // The rest is for the check.
      onProgress?.call(min(1.0, seen.length / total) * 0.8);
      await pace.rest();
    }
    final bytes = await _finish(pages);
    onProgress?.call(1);
    return bytes;
  } catch (error) {
    throw BackupException(
      'The backup was not made, because a part of the stored history cannot '
      'be read.',
      error,
    );
  }
}

/// Adds what is in a backup to the store. It merges in the same way as a sync:
/// nothing here is deleted, and later changes win over the ones in the file.
///
/// The whole file is checked before anything is written. Then the commits are
/// added in short steps, oldest first, so the interface stays usable, and
/// stopping halfway leaves an earlier but complete state.
Future<BackupResult> restoreBackup(
  Store store,
  Uint8List bytes, {
  BackupProgress? onProgress,
}) async {
  final (problem, commits) = await _open(bytes);
  if (problem != null) return BackupResult._(problem: problem);
  onProgress?.call(0.1);

  final before = _count(store);
  Object? cause;
  final pace = _Pace(50);
  for (var done = 0; done < commits.length; done += pace.last) {
    try {
      final end = min(done + pace.next(), commits.length);
      store.applyRemote(commits.sublist(done, end));
    } catch (error) {
      cause = error;
      break;
    }
    onProgress?.call(0.1 + 0.9 * min(1.0, (done + pace.last) / commits.length));
    await pace.rest();
  }
  final added = _count(store) - before;
  return BackupResult._(
    problem: cause == null ? null : BackupProblem.stopped,
    added: added,
    known: cause == null ? commits.length - added : 0,
    cause: cause,
  );
}

// These start isolates from functions of their own, so that nothing but the
// arguments is sent along.

Future<Uint8List> _finish(List<Uint8List> pages) => Isolate.run(() {
  final file = BytesBuilder(copy: false)..add(utf8.encode('$_magic$_format\n'));
  pages.reversed.forEach(file.add);
  final content = file.takeBytes();
  final bytes =
      (BytesBuilder(copy: false)
            ..add(content)
            ..add(utf8.encode('$_seal${sha256.convert(content)}\n')))
          .takeBytes();
  final (problem, _) = _read(bytes);
  if (problem != null) throw FormatException('The check found: $problem');
  return bytes;
});

Future<(BackupProblem?, List<Commit>)> _open(Uint8List bytes) =>
    Isolate.run(() => _read(bytes));

/// The commits of a backup, checked one by one, oldest first.
(BackupProblem?, List<Commit>) _read(Uint8List bytes) {
  final problem = _checkSeal(bytes);
  if (problem != null) return (problem, const []);
  final commits = <Commit>[];
  try {
    final lines = const LineSplitter().convert(utf8.decode(bytes));
    for (final line in lines.sublist(1, lines.length - 1)) {
      final commit = Commit.fromJson(jsonDecode(line));
      if (commit.ops.any((op) => _isDeeper(op.value, _deepest))) {
        return (BackupProblem.damaged, const []);
      }
      commits.add(commit..validate());
    }
  } on FormatException {
    return (BackupProblem.damaged, const []);
  }
  commits.sort((a, b) => a.hlc.compareTo(b.hlc));
  return (null, commits);
}

/// How deep lists and maps in a value may be nested. borrd uses less than ten
/// levels. Without a limit a made-up file could exhaust the stack.
const _deepest = 1000;

bool _isDeeper(Object? value, int levels) => switch (value) {
  List() || Map() when levels == 0 => true,
  List() => value.any((item) => _isDeeper(item, levels - 1)),
  Map() => value.values.any((item) => _isDeeper(item, levels - 1)),
  _ => false,
};

BackupProblem? _checkSeal(Uint8List bytes) {
  final magic = backupStart;
  for (var i = 0; i < magic.length; i++) {
    if (i == bytes.length) return BackupProblem.cutShort;
    if (bytes[i] != magic[i]) return BackupProblem.foreign;
  }
  final firstEnd = bytes.indexOf(_newline);
  if (firstEnd < 0) return BackupProblem.cutShort;
  final format = int.tryParse(
    latin1.decode(bytes.sublist(magic.length, firstEnd)),
  );
  if (format == null || format < 1) return BackupProblem.damaged;
  if (format > _format) return BackupProblem.newer;

  // Lines of commits start with a brace, so the last line that starts like the
  // checksum is the checksum.
  final start = _lastLineWith(ascii.encode(_seal), bytes);
  if (start == null) return BackupProblem.cutShort;
  final found = latin1.decode(bytes.sublist(start));
  final wanted =
      '$_seal${sha256.convert(Uint8List.sublistView(bytes, 0, start))}\n';
  if (found == wanted) return null;
  return wanted.startsWith(found)
      ? BackupProblem.cutShort
      : BackupProblem.damaged;
}

/// Where the last line that starts with [text] begins.
int? _lastLineWith(List<int> text, Uint8List bytes) {
  for (var at = bytes.length - text.length; at > 0; at--) {
    if (bytes[at - 1] != _newline) continue;
    var same = 0;
    while (same < text.length && bytes[at + same] == text[same]) {
      same++;
    }
    if (same == text.length) return at;
  }
  return null;
}

/// How many commits the store holds, found with few and small queries.
int _count(Store store) {
  bool holds(int count) =>
      store.history(limit: 1, offset: count - 1).isNotEmpty;
  if (!holds(1)) return 0;
  var low = 1, high = 2;
  while (holds(high)) {
    low = high;
    high *= 2;
  }
  while (high - low > 1) {
    final middle = (low + high) ~/ 2;
    holds(middle) ? low = middle : high = middle;
  }
  return low;
}

/// Chooses how much to do in one step, so that a step takes about [_target].
class _Pace {
  _Pace(this.last);

  static const _target = Duration(milliseconds: 40);

  /// The size of the running or latest step.
  int last;
  Duration? _took;
  final _watch = Stopwatch();

  int next() {
    if (_took case final took?) {
      final fit = last * _target.inMicroseconds / max(1, took.inMicroseconds);
      last = fit.clamp(last / 2, last * 2.0).round().clamp(10, 5000);
    }
    _watch
      ..reset()
      ..start();
    return last;
  }

  /// Lets the interface draw and react.
  Future<void> rest() {
    _took = _watch.elapsed;
    return Future.delayed(Duration.zero);
  }
}
