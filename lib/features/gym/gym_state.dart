import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import 'gym_data.dart';

/// One exercise as typed.
class RowText {
  RowText({this.name = '', this.sets = '', this.reps = '', this.kg = ''})
    : key = _next++,
      _filled = null;

  RowText.of(Exercise e)
    : key = _next++,
      name = e.name,
      sets = '${e.sets}',
      reps = '${e.reps}',
      kg = _shownKg(e.kg),
      _filled = e.kg;

  static String _shownKg(double kg) => kg == 0 ? '' : kgText(kg);

  static int _next = 0;

  /// Keeps each row's text boxes with it when rows are removed.
  final int key;
  String name, sets, reps, kg;

  /// The weight the row was filled with.
  final double? _filled;

  /// The typed weight, or null when it is wrong. A weight that was not touched
  /// is the one filled in, with all its decimals.
  double? get weight {
    final filled = _filled;
    return filled != null && kg == _shownKg(filled) ? filled : parseKg(kg);
  }

  bool get isBlank => '$name$sets$reps$kg'.trim().isEmpty;
}

/// What was typed into a day or session dialog and is not saved yet.
class Draft {
  Draft({
    required this.name,
    required this.rows,
    this.base,
    this.day,
    this.programDay,
  }) {
    seed = text;
    seedDay = day;
  }

  String name;
  List<RowText> rows;

  /// The stored item the dialog started from, if any.
  Model? base;

  /// The date of a session.
  Day? day;

  /// The weekday whose program filled a new session.
  int? programDay;

  /// Whether the user chose [programDay].
  bool picked = false;

  /// [text] and [day] as filled in, to tell what was changed.
  late String seed;
  late Day? seedDay;

  String get text => [
    name,
    for (final r in rows) '${r.name}|${r.sets}|${r.reps}|${r.kg}',
  ].join('\n');

  bool get typed => text != seed;

  /// Whether something would be lost. Only for a stored session is another
  /// date a change by itself.
  bool get dirty => typed || picked || (base is GymSession && day != seedDay);
}

/// Unsaved drafts by `day:<weekday>` or `session:<id>`, so that closing a
/// dialog never loses them. The empty id is a new session.
final gymDraftsProvider = NotifierProvider<GymDrafts, Map<String, Draft>>(
  GymDrafts.new,
);

class GymDrafts extends Notifier<Map<String, Draft>> {
  @override
  Map<String, Draft> build() => const {};

  /// Keeps [draft] while it differs from what was filled in.
  void keep(String key, Draft draft) {
    if (!draft.dirty) return drop(key);
    if (identical(state[key], draft)) return;
    state = {...state, key: draft};
  }

  void drop(String key) {
    if (state.containsKey(key)) state = {...state}..remove(key);
  }

  /// Moves what was typed for a day along with its workout.
  void swapDays(int a, int b) {
    final first = state['day:$a'], second = state['day:$b'];
    if (first == null && second == null) return;
    // The bases belong to the old days, so the drafts now save in full.
    first?.base = null;
    second?.base = null;
    final next = {...state}
      ..remove('day:$a')
      ..remove('day:$b');
    if (first != null) next['day:$b'] = first;
    if (second != null) next['day:$a'] = second;
    state = next;
  }
}

/// The last change that can be taken back from the Gym page.
final gymUndoProvider =
    NotifierProvider<GymUndo, ({String text, void Function() undo})?>(
      GymUndo.new,
    );

class GymUndo extends Notifier<({String text, void Function() undo})?> {
  @override
  ({String text, void Function() undo})? build() => null;

  void offer(String text, void Function() undo) =>
      state = (text: text, undo: undo);

  void clear() => state = null;
}
