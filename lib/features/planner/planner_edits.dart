import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/undo.dart';
import 'planner_data.dart';

/// Why an Undo was refused: it would have overwritten something newer.
class ChangedSince implements Exception {
  const ChangedSince(this.name);

  final String name;

  @override
  String toString() => '"$name" was changed since.';
}

/// Ticks [task] off, with Undo, or opens it again. Throws if that cannot be
/// saved.
void setDone(BuildContext context, Task task, bool done) {
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = container.read(taskRepoProvider);
  final newest = repo.get(task.id);
  if (newest == null) return;
  final name = taskName(newest);
  final at = done ? container.read(clockProvider).now() : null;
  repo.save(
    newest.copyWith(doneAt: at),
    base: newest,
    message: done ? 'Finished the task "$name"' : 'Reopened the task "$name"',
  );
  if (at == null) return;
  showUndo(context, 'Finished "$name".', () {
    final now = repo.get(task.id);
    if (now == null || !(now.doneAt?.isAtSameMomentAs(at) ?? false)) {
      throw ChangedSince(name);
    }
    repo.save(
      now.copyWith(doneAt: null),
      base: now,
      message: 'Reopened the task "${taskName(now)}"',
    );
  });
}

void deleteTask(BuildContext context, String id) => _delete(
  context,
  ProviderScope.containerOf(context, listen: false).read(taskRepoProvider),
  id,
  what: 'task',
  nameOf: taskName,
);

/// The tasks keep the goal's id, so that Undo brings the links back.
void deleteGoal(BuildContext context, String id) => _delete(
  context,
  ProviderScope.containerOf(context, listen: false).read(goalRepoProvider),
  id,
  what: 'goal',
  nameOf: goalName,
  more: ' Its tasks are still here.',
);

/// Deletes an item, with Undo. Throws if that cannot be saved.
void _delete<T extends Model>(
  BuildContext context,
  Repo<T> repo,
  String id, {
  required String what,
  required String Function(T) nameOf,
  String more = '',
}) {
  final last = repo.get(id);
  if (last == null) return;
  final name = nameOf(last);
  repo.delete(id, message: 'Deleted the $what "$name"');
  showUndo(context, 'Deleted "$name".$more', () {
    if (repo.get(id) != null) throw ChangedSince(name);
    repo.save(last, message: 'Restored the $what "$name"');
  });
}

/// Turns away the second tap of a double tap. A ticked task moves to the end of
/// its list, so that tap would tick the one that takes its place.
class TickGuard {
  static const _wait = Duration(milliseconds: 300);

  Timer? _timer;

  /// Whether a tick counts now.
  bool take() {
    if (_timer?.isActive ?? false) return false;
    _timer = Timer(_wait, () {});
    return true;
  }

  void dispose() => _timer?.cancel();
}
