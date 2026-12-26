import 'package:flutter/material.dart' show TimeOfDay;
import 'package:intl/intl.dart';

import '../core/day.dart';
import '../data/settings.dart';

/// `26/12/2026`, in the order the user chose.
String formatDate(Day day, DateOrder order) {
  final [y, m, d] = day.key.split('-');
  return switch (order) {
    DateOrder.dmy => '$d/$m/$y',
    DateOrder.mdy => '$m/$d/$y',
    DateOrder.ymd => day.key,
  };
}

/// `Sat 26 Dec`, or `Sat, Dec 26` when the month comes first.
String formatShortDay(Day day, DateOrder order) =>
    DateFormat(order == DateOrder.dmy ? 'EEE d MMM' : 'EEE, MMM d')
        .format(day.at(12));

/// `Saturday 26 December`, or `Saturday, December 26`.
String formatLongDay(Day day, DateOrder order) =>
    DateFormat(order == DateOrder.dmy ? 'EEEE d MMMM' : 'EEEE, MMMM d')
        .format(day.at(12));

/// The local time as `15:00`, or `3:00 pm`.
String formatTime(DateTime time, {required bool time24}) {
  final local = time.toLocal();
  final minute = local.minute.toString().padLeft(2, '0');
  if (time24) return '${local.hour.toString().padLeft(2, '0')}:$minute';
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  return '$hour:$minute ${local.hour < 12 ? 'am' : 'pm'}';
}

final _time = RegExp(
  r'^(\d{1,2})(?:[:h.]?(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?$',
  caseSensitive: false,
);

/// Reads a typed time, such as `15:00`, `9`, `930` or `3:30 pm`. Null when it
/// is not a time.
TimeOfDay? readTime(String text) {
  final match = _time.firstMatch(text.trim());
  if (match == null) return null;
  var hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  final half = match[3]?.toLowerCase();
  if (half != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (half.startsWith('p') ? 12 : 0);
  }
  if (hour > 23 || minute > 59) return null;
  return TimeOfDay(hour: hour, minute: minute);
}
