import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_today.dart';
import 'package:borrd/features/planner/planner_today.dart';
import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

final _today = Day(2026, 12, 26);

void _fill(Store store, Clock clock) {
  Change task(
    int i,
    String title,
    int? due, {
    String? goal,
    bool done = false,
  }) => Change.set('task', 't$i', {
    'title': title,
    'due': due == null ? null : '${_today.addDays(due)}',
    'minutes': 15 * (i + 1),
    'goalId': goal,
    'doneAt': done ? testTime.toUtc().toIso8601String() : null,
  });
  Change entry(int back, String text, int mood) => Change.set(
    'diary',
    'diary:${_today.addDays(-back)}',
    {'day': '${_today.addDays(-back)}', 'text': text, 'mood': mood},
  );
  store.commit('fill', [
    const Change.set('settings', 'settings', {'diaryPreviews': true}),
    const Change.set('goal', 'g1', {
      'title': 'Pass thermodynamics exam',
      'percent': 64,
    }),
    const Change.set('goal', 'g2', {
      'title': 'B2 French by June',
      'percent': 38,
    }),
    const Change.set('goal', 'g3', {'title': 'Read 24 books', 'percent': 50}),
    task(0, 'Finish problem set 4', -2, goal: 'g1'),
    task(1, 'Read chapter 7', 0, goal: 'g1'),
    task(2, 'Email the lab group about the shared measurements', 3),
    task(3, 'Buy a notebook', null),
    task(4, 'Return library books', -1, done: true),
    entry(0, 'Start', 4),
    for (var i = 1; i < 6; i++)
      entry(
        i,
        'Went over the lab results with Ana. The second run agrees.',
        i % 5 + 1,
      ),
    Change.set('event', 'e', {
      'title': 'Lab session',
      'start': DateTime(2026, 12, 26, 9).toUtc().toIso8601String(),
    }),
    const Change.set('topic', 'k', {'name': 'Thermodynamics'}),
    Change.set('session', 's', {
      'topicId': 'k',
      'minutes': 45,
      'at': DateTime(2026, 12, 26, 8, 30).toUtc().toIso8601String(),
    }),
  ]);
  final other = Store.memory(clock: clock, device: 'other-beef')
    ..applyRemote(store.commitsSince({}));
  Change text(String text) =>
      Change.set('diary', 'diary:$_today', {'text': text});
  store.commit('a', [text('Quiet morning.\nFinally understood entropy.')]);
  other.commit('b', [text('Quiet morning.\nCalled home after lunch.')]);
  store.applyRemote(other.commitsSince({}));
  other.close();
}

void main() {
  final skip = Platform.environment['SHOTS'] == null;
  for (final (name, child) in <(String, Widget)>[
    ('planner', appPage('planner')),
    ('diary', appPage('diary')),
    (
      'today',
      const SingleChildScrollView(
        padding: EdgeInsets.all(18),
        child: Column(
          spacing: 14,
          children: [PlanBlock(), DiaryBlock(), NoteBlock()],
        ),
      ),
    ),
  ]) {
    for (final width in [390.0, 820.0, 1366.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('$name $width ${brightness.name}', skip: skip, (
          tester,
        ) async {
          final clock = FakeClock(testTime);
          final store = Store.memory(clock: clock, device: 'this-device');
          addTearDown(store.close);
          _fill(store, clock);
          await pumpAt(
            tester,
            RepaintBoundary(
              key: const Key('shot'),
              child: Builder(
                builder: (context) => ColoredBox(
                  color: BorrdTheme.of(context).background,
                  child: child,
                ),
              ),
            ),
            size: Size(width, width < 800 ? 1500 : 900),
            brightness: brightness,
            store: store,
            clock: clock,
          );
          await tester.pumpAndSettle();
          if (name == 'planner') {
            // Shows the Undo bar.
            await tester.tap(find.byType(CheckBox).at(1));
            await tester.pumpAndSettle();
          }
          final box = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('shot')),
          );
          await tester.runAsync(() async {
            final image = await box.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('build/shots/9/$name-${width.toInt()}-${brightness.name}.png')
              ..parent.createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
        });
      }
    }
  }
}
