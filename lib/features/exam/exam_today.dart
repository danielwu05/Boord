import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/nav.dart';
import '../../ui/ui.dart';
import 'exam_data.dart';

/// The next exam, for Today.
class ExamCountdown extends ConsumerWidget {
  const ExamCountdown({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exam = ref.watch(examsInOrderProvider).coming.firstOrNull;
    final days = exam?.day.diff(ref.watch(todayProvider));
    final forecast = exam == null || days == 0
        ? null
        : ref.watch(examForecastProvider(exam.id));
    final recall = (exam?.isOn ?? false ? forecast?.on : forecast?.off)?.recall;
    return Block(
      title: 'Next exam',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          if (exam == null)
            const Empty('No exam coming up.')
          else
            BigNumber(
              value: days == 0 ? 'Today' : full(days!),
              label: days == 0
                  ? examName(exam)
                  : '${days == 1 ? 'day' : 'days'} until ${examName(exam)}',
            ),
          if (recall != null) Text('Expected recall ${expectedText(recall)}.'),
          Btn(
            exam == null ? 'Add an exam' : 'Open exam mode',
            small: true,
            onPressed: () => goTo(context, 'exam', args: exam),
          ),
        ],
      ),
    );
  }
}
