import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';

import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/settings.dart';

/// What the history can be filtered by.
enum HistoryKind {
  planner('Tasks and goals', Icons.check_box_outlined, [
    Task.typeName,
    Goal.typeName,
  ]),
  calendar('Calendar', Icons.calendar_today_outlined, [
    CalEvent.typeName,
    CalFeed.typeName,
    ScheduleBlock.typeName,
  ]),
  study('Study', Icons.school_outlined, [
    Topic.typeName,
    Flashcard.typeName,
    Tag.typeName,
    StudySession.typeName,
    Exam.typeName,
  ]),
  reading('Reading', Icons.menu_book_outlined, [
    Book.typeName,
    Highlight.typeName,
  ]),
  mail('Mail', Icons.mail_outline, [MailAccount.typeName, MailMark.typeName]),
  reviews('Reviews', Icons.replay_outlined, [Review.typeName]),
  diary('Diary', Icons.book_outlined, [DiaryEntry.typeName]),
  habits('Habits', Icons.repeat_outlined, [
    Habit.typeName,
    HabitCheck.typeName,
  ]),
  gym('Gym', Icons.fitness_center_outlined, [
    GymDay.typeName,
    GymSession.typeName,
  ]),
  inbox('Inbox', Icons.inbox_outlined, [InboxItem.typeName]),
  settings('Settings', Icons.settings_outlined, [
    Settings.typeName,
    PageLayout.typeName,
  ]);

  const HistoryKind(this.label, this.icon, this.types);

  final String label;
  final IconData icon;
  final List<String> types;

  /// The kind of the first record that [commit] changed. Null for records of
  /// a newer borrd.
  static HistoryKind? of(Commit commit) {
    final type = commit.ops.firstOrNull?.type;
    for (final kind in values) {
      if (kind.types.contains(type)) return kind;
    }
    return null;
  }
}
