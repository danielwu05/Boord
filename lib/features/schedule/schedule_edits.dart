import '../../data/models.dart';
import '../../data/repo.dart';

/// [before] is null for a block that is added, [after] for one that is removed.
typedef BlockChange = ({ScheduleBlock? before, ScheduleBlock? after});

/// Writes edits of the schedule, one commit each, and takes them back. Undo is
/// a commit as well, so the history shows everything.
class ScheduleEdits {
  ScheduleEdits(this._repos);

  static const _most = 50;

  final Repos _repos;
  final _undo = <_Edit>[], _redo = <_Edit>[];

  /// As stored now.
  List<ScheduleBlock> get blocks => _repos.of(RecordTypes.scheduleBlock).all();

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Returns the blocks as stored. Does nothing when nothing would change.
  /// Throws when it could not be written, as do [undo] and [redo].
  List<ScheduleBlock?> apply(String message, List<BlockChange> changes) {
    final real = [
      for (final c in changes)
        if (c.before != c.after) c,
    ];
    if (real.isEmpty) return const [];
    final done = _write(message, real);
    _undo.add((message: message, changes: done));
    if (_undo.length > _most) _undo.removeAt(0);
    _redo.clear();
    return [for (final c in done) c.after];
  }

  /// Returns what it took back.
  String? undo() {
    if (!canUndo) return null;
    // The step moves once it is written, so a failure can be tried again.
    final edit = _undo.last;
    _write('Undo: ${edit.message}', [
      for (final c in edit.changes) (before: c.after, after: c.before),
    ]);
    _redo.add(_undo.removeLast());
    return edit.message;
  }

  /// Returns what it did again.
  String? redo() {
    if (!canRedo) return null;
    final edit = _redo.last;
    _write('Redo: ${edit.message}', edit.changes);
    _undo.add(_redo.removeLast());
    return edit.message;
  }

  List<BlockChange> _write(String message, List<BlockChange> changes) =>
      _repos.commit(
        message,
        (batch) => [
          for (final (:before, :after) in changes)
            if (after == null)
              (before: before, after: _delete(batch, before!))
            else
              // Without a base, a removed block comes back.
              (before: before, after: batch.save(after, base: before)),
        ],
      );
}

Null _delete(Batch batch, ScheduleBlock block) {
  batch.delete(block);
}

typedef _Edit = ({String message, List<BlockChange> changes});

/// The other blocks at the same time as [block].
List<ScheduleBlock> overlapping(
  ScheduleBlock block,
  Iterable<ScheduleBlock> blocks,
) => [
  for (final other in blocks)
    if (other.id != block.id &&
        other.day == block.day &&
        other.hour < block.hour + block.length &&
        block.hour < other.hour + other.length)
      other,
];

/// What copying [block] to Monday to Friday adds. Days that have it already are
/// left out.
List<ScheduleBlock> weekdayCopies(
  ScheduleBlock block,
  Iterable<ScheduleBlock> blocks,
) => [
  for (var day = 0; day < 5; day++)
    if (day != block.day &&
        !blocks.any(
          (b) => b.day == day && b.hour == block.hour && b.name == block.name,
        ))
      copyOf(block).copyWith(day: day),
];

/// The same block without an id, so that saving it adds one.
ScheduleBlock copyOf(ScheduleBlock block) => ScheduleBlock(
  id: '',
  name: block.name,
  day: block.day,
  hour: block.hour,
  length: block.length,
  tags: block.tags,
  reviews: block.reviews,
);

/// Where each block of one day goes, so that blocks at the same time stand side
/// by side: its lane, and how many lanes share the width.
Map<String, ({int lane, int of})> lanesFor(Iterable<ScheduleBlock> day) {
  final sorted = [...day]
    ..sort((a, b) {
      final order = a.hour - b.hour;
      return order != 0 ? order : b.length - a.length;
    });
  final result = <String, ({int lane, int of})>{};
  var group = <(ScheduleBlock, int)>[];
  var ends = <int>[];
  void close() {
    for (final (block, lane) in group) {
      result[block.id] = (lane: lane, of: ends.length);
    }
    group = [];
    ends = [];
  }

  for (final block in sorted) {
    if (ends.every((end) => end <= block.hour)) close();
    var lane = ends.indexWhere((end) => end <= block.hour);
    if (lane < 0) {
      lane = ends.length;
      ends.add(0);
    }
    ends[lane] = block.hour + block.length;
    group.add((block, lane));
  }
  close();
  return result;
}
