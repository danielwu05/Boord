import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/planner/planner_data.dart';
import 'package:flutter_test/flutter_test.dart';

final today = Day(2026, 12, 26);

Task task(String id, {Day? due, DateTime? doneAt}) =>
    Task(id: id, title: id, due: due, doneAt: doneAt);

void main() {
  test('a task is overdue from the day after it was due, until done', () {
    final yesterday = today.addDays(-1);
    expect(isOverdue(task('a', due: today), today), isFalse);
    expect(isOverdue(task('a', due: yesterday), today), isTrue);
    expect(isOverdue(task('a'), today), isFalse);
    final done = task('a', due: yesterday, doneAt: today.at(9));
    expect(isOverdue(done, today), isFalse);
  });

  test('done tasks come last, the newest first', () {
    final tasks = [
      task('old', doneAt: today.at(8)),
      task('open'),
      task('new', doneAt: today.at(9)),
    ];
    expect(
      [for (final t in inPlannerOrder(tasks)) t.id],
      ['open', 'new', 'old'],
    );
  });

  test("today's tasks are the due, undated and just finished ones", () {
    final tasks = [
      task('late', due: today.addDays(-3)),
      task('today', due: today),
      task('future', due: today.addDays(1)),
      task('undated'),
      task('done', due: today.addDays(1), doneAt: today.at(9)),
      task('done before', due: today, doneAt: today.addDays(-1).at(9)),
    ];
    expect(
      [for (final t in tasksForDay(tasks, today)) t.id],
      ['late', 'today', 'undated', 'done'],
    );
  });

  test('minutes and days read well', () {
    expect(minutesText(45), '45 min');
    expect(minutesText(60), '1 h');
    expect(minutesText(90), '1 h 30 min');
    expect(minutesText(0), '0 min');
    String text(Day day) => dayText(day, DateOrder.dmy, today);
    expect(text(today), 'Today');
    expect(text(today.addDays(1)), 'Tomorrow');
    expect(text(today.addDays(3)), 'Tue 29 Dec');
    expect(text(Day(2027, 1, 2)), 'Sat 2 Jan 2027');
  });
}
