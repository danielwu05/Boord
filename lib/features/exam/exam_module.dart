import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import 'exam_data.dart';
import 'exam_page.dart';
import 'exam_today.dart';

class ExamModule extends FeatureModule {
  const ExamModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'exam',
      title: 'Exam mode',
      icon: Icons.school_outlined,
      group: NavGroup.study,
      builder: _page,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(
      key: 'examc',
      title: 'Exam countdown',
      builder: _countdown,
      startsHidden: true,
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) {
    final today = ref.watch(todayProvider);
    return [
      if (textMatches('New exam', query))
        SearchHit.action(
          title: 'New exam',
          pageId: 'exam',
          args: Exam(id: '', name: '', day: today),
        ),
      if (query.isNotEmpty)
        for (final exam in ref.watch(examsProvider))
          if (textMatches(exam.name, query))
            SearchHit(
              kind: 'Exams',
              title: examName(exam),
              sub: daysTo(exam.day, today),
              pageId: 'exam',
              args: exam,
            ),
    ];
  }

  @override
  List<Notice> notices(Ref ref, Day day) => [
    for (final exam in ref.watch(examsProvider))
      if (const {0, 1, 3, 7}.contains(exam.day.diff(day)))
        Notice(
          id: 'exam ${exam.id} $day',
          kind: NoticeKind.exams,
          title: '${examName(exam)} ${daysTo(exam.day, day)}',
          text: exam.isOn ? 'Exam mode is on' : 'Exam mode is off',
          at: day.at(9),
          until: day.addDays(1).at(0),
          pageId: 'exam',
          args: exam,
        ),
  ];

  static Widget _page(BuildContext context) => const ExamPage();
  static Widget _countdown(BuildContext context) => const ExamCountdown();
}
