import 'dart:convert';

import 'package:flutter/material.dart' show Color, ThemeMode;

import '../core/day.dart';
import '../theme/styles.dart';
import 'models/model.dart';
import 'record.dart';

enum WeekStart {
  monday(0),
  sunday(6),
  saturday(5);

  const WeekStart(this.weekday);

  /// As in [Day.weekday]: Monday is 0, Sunday is 6.
  final int weekday;
}

/// The order of day, month and year in dates shown to the user.
enum DateOrder { dmy, mdy, ymd }

/// How Today shows what to do.
enum PlanningStyle { timeline, list, both }

/// The user's settings, shared by all their devices.
///
/// They are one record, and each setting is its own field, so changes to
/// different settings on two devices are both kept. The defaults are those of
/// the wireframe. Values out of range are moved into it, both when read and in
/// [copyWith].
///
/// Nothing here is device-only, and nothing device-only belongs here. The app
/// lock keeps its own values in the device's secure store. Any other value that
/// must not sync goes in `Store.setDeviceValue`.
class Settings extends Model {
  /// The settings of a new install.
  const Settings()
    : this._(
        theme: ThemeMode.system,
        style: StyleId.classic,
        accent: null,
        font: null,
        corners: 1,
        textSize: 100,
        startPage: 'today',
        weekStart: WeekStart.monday,
        time24: true,
        dateFormat: DateOrder.dmy,
        targetRecall: 0.9,
        dailyCap: 150,
        newPerDay: 20,
        planningStyle: PlanningStyle.timeline,
        tabs: const ['today', 'calendar', 'cards', 'habits'],
        quickAccess: const ['log', 'cards', 'diary', 'calendar'],
        birthDate: null,
        lifeYears: 90,
        userName: '',
        useWindows: true,
        useFreeTime: true,
        protectBusy: true,
        diaryPreviews: false,
        notifyReviews: true,
        notifyEvents: true,
        notifyExams: true,
        notifyMail: true,
        notifyHabits: true,
        notifyDiary: false,
        quietHours: true,
      );

  const Settings._({
    required this.theme,
    required this.style,
    required this.accent,
    required this.font,
    required this.corners,
    required this.textSize,
    required this.startPage,
    required this.weekStart,
    required this.time24,
    required this.dateFormat,
    required this.targetRecall,
    required this.dailyCap,
    required this.newPerDay,
    required this.planningStyle,
    required this.tabs,
    required this.quickAccess,
    required this.birthDate,
    required this.lifeYears,
    required this.userName,
    required this.useWindows,
    required this.useFreeTime,
    required this.protectBusy,
    required this.diaryPreviews,
    required this.notifyReviews,
    required this.notifyEvents,
    required this.notifyExams,
    required this.notifyMail,
    required this.notifyHabits,
    required this.notifyDiary,
    required this.quietHours,
  });

  factory Settings.fromRecord(Record r) => Settings._read(r.fields);

  factory Settings._read(Map<String, Object?> f) {
    const d = Settings();
    final font = f['font'];
    return Settings._(
      theme: readEnum(ThemeMode.values, f['theme'], d.theme),
      style: readEnum(StyleId.values, f['style'], d.style),
      accent: _readColor(f['accent']),
      font: fonts.contains(font) ? font as String : null,
      corners: _readDouble(f['corners'], or: d.corners, min: 0, max: 2),
      textSize: readInt(f['textSize'], or: d.textSize, min: 80, max: 160),
      startPage: switch (f['startPage']) {
        final String page when page.isNotEmpty => page,
        _ => d.startPage,
      },
      weekStart: readEnum(WeekStart.values, f['weekStart'], d.weekStart),
      time24: _readBool(f['time24'], d.time24),
      dateFormat: readEnum(DateOrder.values, f['dateFormat'], d.dateFormat),
      targetRecall: _readDouble(
        f['targetRecall'],
        or: d.targetRecall,
        min: 0.70,
        max: 0.97,
      ),
      dailyCap: readInt(f['dailyCap'], or: d.dailyCap),
      newPerDay: readInt(f['newPerDay'], or: d.newPerDay),
      planningStyle: readEnum(
        PlanningStyle.values,
        f['planningStyle'],
        d.planningStyle,
      ),
      tabs: _readPages(f['tabs'], d.tabs, max: maxTabs),
      quickAccess: _readPages(f['quickAccess'], d.quickAccess),
      birthDate: readDayOrNull(f['birthDate']),
      lifeYears: readInt(f['lifeYears'], or: d.lifeYears, min: 1, max: 120),
      userName: readText(f['userName']),
      useWindows: _readBool(f['useWindows'], d.useWindows),
      useFreeTime: _readBool(f['useFreeTime'], d.useFreeTime),
      protectBusy: _readBool(f['protectBusy'], d.protectBusy),
      diaryPreviews: _readBool(f['diaryPreviews'], d.diaryPreviews),
      notifyReviews: _readBool(f['notifyReviews'], d.notifyReviews),
      notifyEvents: _readBool(f['notifyEvents'], d.notifyEvents),
      notifyExams: _readBool(f['notifyExams'], d.notifyExams),
      notifyMail: _readBool(f['notifyMail'], d.notifyMail),
      notifyHabits: _readBool(f['notifyHabits'], d.notifyHabits),
      notifyDiary: _readBool(f['notifyDiary'], d.notifyDiary),
      quietHours: _readBool(f['quietHours'], d.quietHours),
    );
  }

  static const typeName = 'settings';

  /// The id of the only settings record.
  static const recordId = 'settings';

  /// The most pages the phone's tab bar holds, besides More.
  static const maxTabs = 4;

  /// The fonts [font] can be.
  static const fonts = [
    'Red Hat Text',
    'Inter',
    'Manrope',
    'Geist',
    'Nunito',
    'Space Grotesk',
    'Fredoka',
    'Sora',
    'Atkinson Hyperlegible',
    'JetBrains Mono',
  ];

  final ThemeMode theme;
  final StyleId style;

  /// Opaque. Null uses the style's own colour.
  final Color? accent;

  /// One of [fonts]. Null uses the style's own.
  final String? font;

  /// What the style's corner sizes are multiplied by, from 0 (square) to 2.
  final double corners;

  /// Percent, from 80 to 160.
  final int textSize;

  /// The id of the page the app opens on. It may be one this version of borrd
  /// does not have.
  final String startPage;
  final WeekStart weekStart;

  /// 24-hour times rather than am and pm.
  final bool time24;
  final DateOrder dateFormat;

  /// The recall to schedule reviews for, from 0.70 to 0.97.
  final double targetRecall;

  /// The most reviews in a day. 0 means no limit.
  final int dailyCap;

  /// New cards a day.
  final int newPerDay;
  final PlanningStyle planningStyle;

  /// Ids of the pages in the phone's tab bar, at most [maxTabs]. They may
  /// include pages this version of borrd does not have.
  final List<String> tabs;

  /// Ids of the pages in Today's quick access, with the same caution.
  final List<String> quickAccess;

  /// Null until the user gives it.
  final Day? birthDate;

  /// How many years Weeks of life shows.
  final int lifeYears;

  /// Empty until the user gives it.
  final String userName;

  /// Place reviews in review windows first.
  final bool useWindows;

  /// Place reviews in free time when the windows are full.
  final bool useFreeTime;

  /// Keep blocks that are not for reviews free of reviews.
  final bool protectBusy;

  /// Show the diary's text where it is previewed outside the diary.
  final bool diaryPreviews;

  /// What to remind the user of.
  final bool notifyReviews,
      notifyEvents,
      notifyExams,
      notifyMail,
      notifyHabits,
      notifyDiary;

  /// No notifications at night.
  final bool quietHours;

  @override
  String get id => recordId;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'theme': theme.name,
    'style': style.name,
    'accent': accent == null ? null : _writeColor(accent!),
    'font': font,
    'corners': corners,
    'textSize': textSize,
    'startPage': startPage,
    'weekStart': weekStart.name,
    'time24': time24,
    'dateFormat': dateFormat.name,
    'targetRecall': targetRecall,
    'dailyCap': dailyCap,
    'newPerDay': newPerDay,
    'planningStyle': planningStyle.name,
    'tabs': tabs,
    'quickAccess': quickAccess,
    'birthDate': birthDate?.key,
    'lifeYears': lifeYears,
    'userName': userName,
    'useWindows': useWindows,
    'useFreeTime': useFreeTime,
    'protectBusy': protectBusy,
    'diaryPreviews': diaryPreviews,
    'notifyReviews': notifyReviews,
    'notifyEvents': notifyEvents,
    'notifyExams': notifyExams,
    'notifyMail': notifyMail,
    'notifyHabits': notifyHabits,
    'notifyDiary': notifyDiary,
    'quietHours': quietHours,
  };

  Settings copyWith({
    ThemeMode? theme,
    StyleId? style,
    Object? accent = keep,
    Object? font = keep,
    double? corners,
    int? textSize,
    String? startPage,
    WeekStart? weekStart,
    bool? time24,
    DateOrder? dateFormat,
    double? targetRecall,
    int? dailyCap,
    int? newPerDay,
    PlanningStyle? planningStyle,
    List<String>? tabs,
    List<String>? quickAccess,
    Object? birthDate = keep,
    int? lifeYears,
    String? userName,
    bool? useWindows,
    bool? useFreeTime,
    bool? protectBusy,
    bool? diaryPreviews,
    bool? notifyReviews,
    bool? notifyEvents,
    bool? notifyExams,
    bool? notifyMail,
    bool? notifyHabits,
    bool? notifyDiary,
    bool? quietHours,
  }) {
    // Reading the values back is what keeps them in range.
    return Settings._read(
      Settings._(
        theme: theme ?? this.theme,
        style: style ?? this.style,
        accent: orKeep(accent, this.accent),
        font: orKeep(font, this.font),
        corners: corners ?? this.corners,
        textSize: textSize ?? this.textSize,
        startPage: startPage ?? this.startPage,
        weekStart: weekStart ?? this.weekStart,
        time24: time24 ?? this.time24,
        dateFormat: dateFormat ?? this.dateFormat,
        targetRecall: targetRecall ?? this.targetRecall,
        dailyCap: dailyCap ?? this.dailyCap,
        newPerDay: newPerDay ?? this.newPerDay,
        planningStyle: planningStyle ?? this.planningStyle,
        tabs: tabs ?? this.tabs,
        quickAccess: quickAccess ?? this.quickAccess,
        birthDate: orKeep(birthDate, this.birthDate),
        lifeYears: lifeYears ?? this.lifeYears,
        userName: userName ?? this.userName,
        useWindows: useWindows ?? this.useWindows,
        useFreeTime: useFreeTime ?? this.useFreeTime,
        protectBusy: protectBusy ?? this.protectBusy,
        diaryPreviews: diaryPreviews ?? this.diaryPreviews,
        notifyReviews: notifyReviews ?? this.notifyReviews,
        notifyEvents: notifyEvents ?? this.notifyEvents,
        notifyExams: notifyExams ?? this.notifyExams,
        notifyMail: notifyMail ?? this.notifyMail,
        notifyHabits: notifyHabits ?? this.notifyHabits,
        notifyDiary: notifyDiary ?? this.notifyDiary,
        quietHours: quietHours ?? this.quietHours,
      ).toFields(),
    );
  }
}

bool _readBool(Object? value, bool or) => value is bool ? value : or;

double _readDouble(
  Object? value, {
  required double or,
  required double min,
  required double max,
}) => value is num && value.isFinite ? value.clamp(min, max).toDouble() : or;

/// Page ids without repeats, or [or] when the list is damaged. An empty list is
/// a choice of the user.
///
/// Equal lists are the same object, so that `select` on a list notices only
/// changes to it.
List<String> _readPages(Object? value, List<String> or, {int? max}) {
  if (value is! List || value.any((id) => id is! String || id.isEmpty)) {
    return or;
  }
  final pages = value.cast<String>().toSet().take(max ?? value.length);
  final key = jsonEncode([...pages]);
  if (key == jsonEncode(or)) return or;
  return _pageLists[key] ??= List.unmodifiable(pages);
}

/// Every page list read so far. There are only as many as the user arranged.
final _pageLists = <String, List<String>>{};

final _hexColor = RegExp(r'^#[0-9a-fA-F]{6}$');

Color? _readColor(Object? value) => value is String && _hexColor.hasMatch(value)
    ? Color(0xff000000 | int.parse(value.substring(1), radix: 16))
    : null;

String _writeColor(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
