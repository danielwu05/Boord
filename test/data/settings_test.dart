import 'package:borrd/core/day.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/theme/styles.dart';
import 'package:flutter/material.dart' show Color, ThemeMode;
import 'package:flutter_test/flutter_test.dart';

Settings read(Map<String, Object?> fields) => Settings.fromRecord(
  Record(type: Settings.typeName, id: Settings.recordId, fields: fields),
);

void main() {
  test('the defaults are the ones the wireframe starts with', () {
    for (final s in [const Settings(), read(const {})]) {
      expect(s.theme, ThemeMode.system);
      expect(s.style, StyleId.classic);
      expect(s.accent, isNull);
      expect(s.font, isNull);
      expect(s.corners, 1);
      expect(s.textSize, 100);
      expect(s.startPage, 'today');
      expect(s.weekStart, WeekStart.monday);
      expect(s.time24, isTrue);
      expect(s.dateFormat, DateOrder.dmy);
      expect(s.targetRecall, 0.9);
      expect(s.dailyCap, 150);
      expect(s.newPerDay, 20);
      expect(s.planningStyle, PlanningStyle.timeline);
      expect(s.tabs, ['today', 'calendar', 'cards', 'habits']);
      expect(s.quickAccess, ['log', 'cards', 'diary', 'calendar']);
      expect(s.birthDate, isNull);
      expect(s.lifeYears, 90);
      expect(s.userName, '');
      expect(s.useWindows, isTrue);
      expect(s.useFreeTime, isTrue);
      expect(s.protectBusy, isTrue);
      expect(s.diaryPreviews, isFalse);
    }
    expect(const Settings(), read(const {}));
  });

  test('every setting survives a round trip', () {
    final s = const Settings().copyWith(
      theme: ThemeMode.dark,
      style: StyleId.rosewood,
      accent: const Color(0xff0a0b0c),
      font: 'Inter',
      corners: 1.6,
      textSize: 130,
      startPage: 'planner',
      weekStart: WeekStart.saturday,
      time24: false,
      dateFormat: DateOrder.ymd,
      targetRecall: 0.85,
      dailyCap: 0,
      newPerDay: 40,
      planningStyle: PlanningStyle.both,
      tabs: ['diary'],
      quickAccess: [],
      birthDate: Day(2000, 3, 14),
      lifeYears: 100,
      userName: 'Ana',
      useWindows: false,
      useFreeTime: false,
      protectBusy: false,
      diaryPreviews: true,
      notifyReviews: false,
      notifyEvents: false,
      notifyExams: false,
      notifyMail: false,
      notifyHabits: false,
      notifyDiary: true,
      quietHours: false,
    );
    expect(read(s.toFields()), s);
    expect(read(s.toFields()).accent, const Color(0xff0a0b0c));
    final defaults = const Settings().toFields();
    for (final MapEntry(:key, :value) in s.toFields().entries) {
      expect(value, isNot(defaults[key]), reason: '$key was not changed');
    }
  });

  test('settings that may be empty can be cleared', () {
    final s = const Settings().copyWith(
      accent: const Color(0xff112233),
      font: 'Inter',
      birthDate: Day(2000, 1, 1),
    );
    final kept = s.copyWith(userName: 'x');
    expect(kept.accent, const Color(0xff112233));
    expect(kept.font, 'Inter');
    expect(kept.birthDate, Day(2000, 1, 1));
    final cleared = s.copyWith(accent: null, font: null, birthDate: null);
    expect(cleared, const Settings());
  });

  test('target recall stays between 70% and 97%', () {
    double recall(double v) =>
        const Settings().copyWith(targetRecall: v).targetRecall;
    expect(recall(0.5), 0.70);
    expect(recall(0.70), 0.70);
    expect(recall(0.97), 0.97);
    expect(recall(1), 0.97);
    expect(recall(double.nan), 0.9);
    expect(read({'targetRecall': 90}).targetRecall, 0.97);
    expect(read({'targetRecall': '0.8'}).targetRecall, 0.9);
  });

  test('other numbers and lists stay in range', () {
    final s = const Settings().copyWith(
      textSize: 500,
      corners: -1,
      dailyCap: -5,
      newPerDay: -5,
      lifeYears: 0,
      tabs: ['a', 'b', 'a', 'c', 'd', 'e'],
    );
    expect(s.textSize, 160);
    expect(s.corners, 0);
    expect(s.dailyCap, 0);
    expect(s.newPerDay, 0);
    expect(s.lifeYears, 1);
    expect(s.tabs, ['a', 'b', 'c', 'd']);
  });

  test('damaged values give the defaults and never throw', () {
    for (final bad in <Object?>[
      null,
      'nope',
      -1.5,
      true,
      [1],
      {'a': 1},
    ]) {
      final s = read({
        for (final key in const Settings().toFields().keys) key: bad,
      });
      expect(s.theme, ThemeMode.system);
      expect(s.style, StyleId.classic);
      expect(s.accent, isNull);
      expect(s.font, isNull);
      expect(s.weekStart, WeekStart.monday);
      expect(s.birthDate, isNull);
    }
    expect(read({'startPage': ''}).startPage, 'today');
  });

  test('a damaged page list gives the defaults, an empty one stays empty', () {
    const d = Settings();
    for (final bad in <Object?>[
      null,
      'today',
      [1, 2],
      [null],
      [''],
      ['diary', 3],
    ]) {
      final s = read({'tabs': bad, 'quickAccess': bad});
      expect((s.tabs, s.quickAccess), (d.tabs, d.quickAccess), reason: '$bad');
    }
    final empty = read({'tabs': <Object?>[], 'quickAccess': <Object?>[]});
    expect(empty.tabs, isEmpty);
    expect(empty.quickAccess, isEmpty);
  });

  test('equal page lists are the same object', () {
    final a = read({
      'tabs': ['diary', 'gym'],
    });
    final b = read({
      'tabs': ['diary', 'gym'],
      'userName': 'Ana',
    });
    expect(b.tabs, same(a.tabs));
    expect(b.copyWith(userName: 'x').tabs, same(a.tabs));
    expect(read(const {}).tabs, same(const Settings().tabs));
    expect(a.copyWith(tabs: ['gym', 'diary']).tabs, ['gym', 'diary']);
    expect(() => a.tabs.add('x'), throwsUnsupportedError);
  });

  test('the first weekday follows the Day numbering', () {
    expect(WeekStart.monday.weekday, 0);
    expect(WeekStart.sunday.weekday, 6);
    expect(WeekStart.saturday.weekday, 5);
  });
}
