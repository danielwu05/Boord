import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../review/exams.dart';

String examName(Exam exam) =>
    exam.name.trim().isEmpty ? 'Exam without a name' : exam.name;

/// An expected recall in percent. Never 100%, since nothing is certain.
String expectedText(double? share) =>
    share == null ? '–' : '${min(99, (share * 100).round())}%';

/// `today`, `tomorrow`, `in 12 days`, `yesterday`, `3 days ago`.
String daysTo(Day day, Day today) => switch (day.diff(today)) {
  0 => 'today',
  1 => 'tomorrow',
  -1 => 'yesterday',
  final n when n < 0 => '${-n} days ago',
  final n => 'in $n days',
};

/// The exams from today on, the next one first, and the past ones, the last one
/// first.
final examsInOrderProvider = Provider<({List<Exam> coming, List<Exam> past})>((
  ref,
) {
  final today = ref.watch(todayProvider);
  final all = ref.watch(examsProvider);
  return (
    coming: [
      for (final exam in all)
        if (exam.day.compareTo(today) >= 0) exam,
    ],
    past: [
      for (final exam in all.reversed)
        if (exam.day.compareTo(today) < 0) exam,
    ],
  );
});

/// What the exam is expected to go like with exam mode on, and with it off.
final examForecastProvider = Provider.autoDispose
    .family<({ExamForecast on, ExamForecast off})?, String>((ref, id) {
      final exam = ref.watch(examsProvider.select((all) => all.byId(id)));
      if (exam == null) return null;
      ExamForecast of(Exam exam) => ExamForecast.of(
        exam,
        engine: ref.watch(reviewEngineProvider),
        history: ref.watch(reviewHistoryProvider),
        cards: ref.watch(flashcardsProvider),
        topics: ref.watch(topicsProvider),
        now: ref.watch(clockProvider).now(),
        today: ref.watch(todayProvider),
      );
      return (
        on: of(exam.copyWith(isOn: true)),
        off: of(exam.copyWith(isOn: false)),
      );
    });
