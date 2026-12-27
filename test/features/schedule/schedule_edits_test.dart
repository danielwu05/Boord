import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/features/schedule/schedule_edits.dart';
import 'package:flutter_test/flutter_test.dart';

import '../calendar/helpers.dart';

ScheduleBlock _block(String id, int hour, int length, {int day = 0}) =>
    ScheduleBlock(id: id, name: id, day: day, hour: hour, length: length);

void main() {
  test('undo and redo cover adding, changing and removing', () {
    final data = TestData();
    final edits = ScheduleEdits(data.repos);
    final gym = edits.apply('Add', [
      (before: null, after: _block('', 7, 1).copyWith(name: 'Gym')),
    ]).single!;
    final later = gym.copyWith(hour: 9);
    edits.apply('Move', [(before: gym, after: later)]);
    edits.apply('Remove', [(before: later, after: null)]);
    expect(data.blocks, isEmpty);

    expect(edits.undo(), 'Remove');
    expect(data.blocks, [later]);
    edits.undo();
    expect(data.blocks, [gym]);
    edits.undo();
    expect(data.blocks, isEmpty);
    expect(edits.canUndo, isFalse);
    expect(edits.undo(), isNull);

    edits.redo();
    expect(data.blocks, [gym]);
    edits.redo();
    edits.redo();
    expect(data.blocks, isEmpty);
    expect(edits.canRedo, isFalse);
    expect(data.messages, hasLength(9));
    expect(data.messages.first, 'Redo: Remove');

    edits.undo();
    edits.apply('Again', [(before: later, after: later.copyWith(day: 3))]);
    expect(edits.canRedo, isFalse);
  });

  test('an edit without changes is no commit and no step', () {
    final data = TestData();
    final gym = data.block('Gym', 0, 7);
    final edits = ScheduleEdits(data.repos);
    expect(edits.apply('Nothing', [(before: gym, after: gym)]), isEmpty);
    expect(edits.canUndo, isFalse);
    expect(data.messages, hasLength(1));
  });

  test('a step that could not be written can be tried again', () {
    final data = TestData();
    final repos = Repos(data.failing, clock: data.clock);
    addTearDown(repos.dispose);
    final gym = data.block('Gym', 0, 7);
    final edits = ScheduleEdits(repos)
      ..apply('Move', [(before: gym, after: gym.copyWith(hour: 9))]);
    data.failing.failing = true;
    expect(edits.undo, throwsStateError);
    data.failing.failing = false;
    expect(edits.canRedo, isFalse);
    expect(edits.undo(), 'Move');
    expect(data.blocks, [gym]);
    data.failing.failing = true;
    expect(edits.redo, throwsStateError);
    data.failing.failing = false;
    expect(edits.canUndo, isFalse);
    expect(edits.redo(), 'Move');
    expect(data.blocks.single.hour, 9);
  });

  test('undo keeps what another device changed meanwhile', () {
    final data = TestData();
    final gym = data.block('Gym', 0, 7);
    final edits = ScheduleEdits(data.repos)
      ..apply('Move', [(before: gym, after: gym.copyWith(hour: 9))]);
    data.save(data.blocks.single.copyWith(name: 'Swimming'));
    edits.undo();
    expect(data.blocks.single.hour, 7);
    expect(data.blocks.single.name, 'Swimming');
  });

  test('blocks that only touch do not overlap', () {
    final a = _block('a', 9, 2), b = _block('b', 11, 1);
    final c = _block('c', 10, 1), d = _block('d', 10, 1, day: 1);
    expect(overlapping(a, [a, b, c, d]), [c]);
  });

  test('blocks at the same time get lanes of their own', () {
    final lanes = lanesFor([
      _block('a', 8, 4),
      _block('b', 9, 1),
      _block('c', 9, 1),
      _block('d', 10, 1),
      _block('e', 12, 1),
    ]);
    expect(lanes['a'], (lane: 0, of: 3));
    expect(lanes['b'], (lane: 1, of: 3));
    expect(lanes['c'], (lane: 2, of: 3));
    expect(lanes['d'], (lane: 1, of: 3));
    expect(lanes['e'], (lane: 0, of: 1));
  });

  test('copies to weekdays leave out the days that have the block', () {
    final gym = _block('a', 7, 1, day: 5).copyWith(name: 'Gym');
    final days = weekdayCopies(gym, [
      gym,
      _block('b', 7, 2, day: 1).copyWith(name: 'Gym'),
      _block('c', 8, 1, day: 2).copyWith(name: 'Gym'),
    ]).map((b) => b.day);
    expect(days, [0, 2, 3, 4]);
  });
}
