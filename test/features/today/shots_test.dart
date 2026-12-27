import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/history/history_page.dart';
import 'package:borrd/features/today/quick_access.dart';
import 'package:borrd/features/today/today_header.dart';
import 'package:borrd/features/today/todo_block.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../settings/shots.dart';

/// Draws Today's own blocks and the history, to look at.
void main() {
  late FakeClock clock;
  late Store store;

  void fill() {
    clock = FakeClock(testTime.subtract(const Duration(days: 1)));
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    final repos = Repos(store, clock: clock);
    addTearDown(repos.dispose);
    final today = Day(2026, 12, 26);
    final tasks = repos.of(RecordTypes.task);
    final read = tasks.save(
      Task(id: '', title: 'Read chapter 3', due: today, minutes: 45),
      message: 'Added the task "Read chapter 3"',
    );
    repos.commit('Added the topic "Thermodynamics"', (b) {
      final topic = b.save(const Topic(id: '', name: 'Thermodynamics'));
      b.save(
        Review(
          id: '',
          itemId: topic.id,
          kind: ItemKind.topic,
          grade: 3,
          at: testTime.subtract(const Duration(days: 30)),
          method: ReviewMethod.blurt,
        ),
      );
      for (var i = 0; i < 18; i++) {
        b.save(Flashcard(id: '', topicId: topic.id, front: '$i', back: 'b'));
      }
    });
    clock.current = testTime.subtract(const Duration(minutes: 50));
    final done = tasks.save(
      Task(id: '', title: 'Email the lab report', due: today),
      message: 'Added the task "Email the lab report"',
    );
    tasks.save(
      Task(
        id: '',
        title: 'Finish problem set 4 for linear algebra and hand it in',
        due: today.addDays(-2),
        minutes: 60,
      ),
      message:
          'Added the task "Finish problem set 4 for linear algebra and hand '
          'it in"',
    );
    repos
        .of(RecordTypes.calEvent)
        .save(
          CalEvent(
            id: '',
            title: 'Group study',
            start: today.at(15),
            end: today.at(16),
          ),
          message: 'Added the event "Group study"',
        );
    repos
        .of(RecordTypes.habit)
        .save(
          const Habit(id: '', name: 'Read 20 pages'),
          message: 'Added the habit "Read 20 pages"',
        );
    final old = [
      for (var i = 0; i < 3; i++)
        tasks.save(
          Task(id: '', title: 'Old task ${i + 1}'),
          message: 'Added the task "Old task ${i + 1}"',
        ),
    ];
    repos.commit('Deleted 3 old tasks', (b) => old.forEach(b.delete));
    clock.current = testTime.subtract(const Duration(minutes: 5));
    tasks.save(
      done.copyWith(doneAt: clock.now()),
      message: 'Finished the task "Email the lab report"',
    );
    tasks.save(
      read.copyWith(title: 'Read chapter 3 and 4', minutes: 75),
      message: 'Changed the task "Read chapter 3 and 4"',
    );
    repos
        .of(RecordTypes.settings)
        .save(
          const Settings().copyWith(
            userName: 'Marina',
            planningStyle: PlanningStyle.list,
          ),
          message: 'Changed the planning style to List',
        );
    clock.current = testTime;
  }

  for (final brightness in Brightness.values) {
    for (final (name, size) in const [
      ('390', Size(390, 1150)),
      ('820', Size(820, 1000)),
      ('1366', Size(1366, 800)),
    ]) {
      Widget framed(Widget child) => Padding(
        padding: EdgeInsets.fromLTRB(size.width > 1000 ? 250 : 14, 14, 14, 0),
        child: child,
      );
      final look = '$name-${brightness.name}';

      testWidgets('today $look', skip: !drawShots, (tester) async {
        fill();
        await pumpAt(
          tester,
          framed(
            const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TodayHeader(),
                TodoBlock(),
                SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(width: 362, child: QuickAccess()),
                ),
              ],
            ),
          ),
          size: size,
          store: store,
          clock: clock,
          brightness: brightness,
        );
        await tester.pumpAndSettle();
        await saveShot(tester, 'today-$look');
      });

      testWidgets('history $look', skip: !drawShots, (tester) async {
        fill();
        await pumpAt(
          tester,
          framed(const HistoryPage()),
          size: size,
          store: store,
          clock: clock,
          brightness: brightness,
        );
        await tester.pumpAndSettle();
        await saveShot(tester, 'history-$look');
        await tester.tap(find.text('Changed the task "Read chapter 3 and 4"'));
        await tester.pumpAndSettle();
        await saveShot(tester, 'details-$look');
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Deleted 3 old tasks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bring these back'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bring them back'));
        await tester.pumpAndSettle();
        await saveShot(tester, 'brought-back-$look');
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Changed the planning style to List'));
        await tester.pumpAndSettle();
        await saveShot(tester, 'settings-change-$look');
      });
    }
  }
}
