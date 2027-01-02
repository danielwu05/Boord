import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../stats/coming_reviews.dart' show countReviews;
import 'exam_data.dart';
import 'exam_dialog.dart';

/// The exams, and how well the reviews prepare for the chosen one. Opened with
/// an [Exam] it shows that one, and with one without an id it starts a new one.
class ExamPage extends ConsumerStatefulWidget {
  const ExamPage({super.key});

  @override
  ConsumerState<ExamPage> createState() => _ExamPageState();
}

class _ExamPageState extends ConsumerState<ExamPage> {
  /// The chosen exam. Null shows the next one.
  String? _id;
  bool _started = false, _isEditing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final exam = argsOf<Exam>(context);
    if (exam == null) return;
    if (exam.id.isNotEmpty) {
      _id = exam.id;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _edit(exam);
    });
  }

  Future<void> _edit(Exam? exam) async {
    if (_isEditing) return;
    _isEditing = true;
    try {
      final saved = await editExam(
        context,
        exam ?? Exam(id: '', name: '', day: ref.read(todayProvider)),
      );
      if (saved != null && mounted) setState(() => _id = saved);
    } finally {
      _isEditing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:coming, :past) = ref.watch(examsInOrderProvider);
    final all = [...coming, ...past];
    final exam = all.byId(_id) ?? all.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Exam mode',
          sub: 'Reviews come earlier, so that you remember most on exam day',
          actions: [
            if (exam != null)
              Btn(
                'Make a study plan',
                onPressed: () => goTo(context, 'plan', args: exam),
              ),
            Btn(
              'Exam',
              icon: Icons.add,
              primary: true,
              onPressed: () => _edit(null),
            ),
          ],
        ),
        if (exam == null)
          const Block(
            child: Empty(
              'No exams yet. Add one with its day and topics, and borrd moves '
              'your reviews so that you know most on that day.',
            ),
          )
        else
          TwoCol(
            first: _Exams(
              exams: all,
              chosen: exam.id,
              onChoose: (id) => setState(() => _id = id),
            ),
            second: _Details(
              key: ValueKey(exam.id),
              exam: exam,
              onEdit: () => _edit(exam),
            ),
          ),
      ],
    );
  }
}

class _Exams extends ConsumerWidget {
  const _Exams({
    required this.exams,
    required this.chosen,
    required this.onChoose,
  });

  final List<Exam> exams;
  final String chosen;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return Block(
      title: 'Exams',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final exam in exams)
            Semantics(
              selected: exam.id == chosen,
              child: ListRow(
                leading: Dot(
                  color: exam.id == chosen
                      ? BorrdTheme.of(context).accent
                      : BorrdTheme.of(context).fill2,
                ),
                text: examName(exam),
                sub:
                    '${formatShortDay(exam.day, order)} · '
                    '${daysTo(exam.day, today)}',
                trailing: exam.day.compareTo(today) <= 0
                    ? null
                    : ChipLabel(exam.isOn ? 'on' : 'off', accent: exam.isOn),
                onTap: () => onChoose(exam.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({super.key, required this.exam, required this.onEdit});

  final Exam exam;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final days = exam.day.diff(today);
    void save(Exam changed, String message) => tryWrite(
      context,
      () => ref
          .read(examRepoProvider)
          .save(changed, base: exam, message: message),
    );
    final name = examName(exam);
    final topics = [
      for (final topic in ref.watch(topicsProvider))
        if (exam.topics.contains(topic.id)) topic,
    ];
    return Block(
      title: name,
      trailing: Btn('Edit', small: true, onPressed: onEdit),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            '${formatLongDay(exam.day, order)} ${exam.day.year}, '
            '${daysTo(exam.day, today)}',
            style: quiet,
          ),
          if (days <= 0)
            Text(
              days == 0
                  ? 'Good luck today. Your reviews are back to normal.'
                  : 'This exam is over. Your reviews are back to normal.',
            )
          else if (topics.isEmpty) ...[
            const Empty(
              'Choose the topics that this exam covers, and borrd moves their '
              'reviews.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn('Choose topics', primary: true, onPressed: onEdit),
            ),
          ] else ...[
            CheckRow(
              value: exam.isOn,
              text: 'Exam mode for this exam',
              sub: 'Turns itself off on the day of the exam',
              onChanged: (on) => save(
                exam.copyWith(isOn: on),
                'Turned exam mode ${on ? 'on' : 'off'} for "$name"',
              ),
            ),
            _Expected(exam),
            if (exam.isOn) ...[
              Field(
                label: 'Never let recall fall below',
                child: Seg<int>(
                  options: const [(90, '90%'), (95, '95%'), (98, '98%')],
                  value: exam.target,
                  onChanged: (target) => save(
                    exam.copyWith(target: target),
                    'Set the target recall for "$name" to $target%',
                  ),
                ),
              ),
              CheckRow(
                value: exam.extraPass,
                text: 'Extra pass in the last 2 days',
                sub: 'Everything you have learned comes up once more',
                onChanged: (on) => save(
                  exam.copyWith(extraPass: on),
                  'Turned the extra pass ${on ? 'on' : 'off'} for "$name"',
                ),
              ),
            ],
            _Days(exam),
            _Topics(exam, topics),
          ],
        ],
      ),
    );
  }
}

class _Expected extends ConsumerWidget {
  const _Expected(this.exam);

  final Exam exam;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(examForecastProvider(exam.id));
    if (forecast == null) return const SizedBox();
    final shown = exam.isOn ? forecast.on : forecast.off;
    final other = exam.isOn ? forecast.off : forecast.on;
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    if (shown.recall == null) {
      return const Empty(
        'Nothing of this exam was reviewed yet. Start with its cards, and '
        'borrd can say how much you will remember.',
      );
    }
    final newPerDay = ref.watch(settingsProvider.select((s) => s.newPerDay));
    final cards = shown.newCards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        BigNumber(
          value: expectedText(shown.recall),
          accent: exam.isOn,
          label: 'expected recall on exam day, if you do your reviews',
        ),
        Text(
          '${expectedText(other.recall)} ${exam.isOn ? 'without' : 'with'} exam '
          'mode',
          style: quiet,
        ),
        if (cards > 0)
          Text(
            '${full(cards)} ${cards == 1 ? 'card is' : 'cards are'} not '
            'started yet and not counted here. You learn up to '
            '${full(newPerDay)} new cards a day.',
            style: quiet,
          ),
      ],
    );
  }
}

class _Days extends ConsumerWidget {
  const _Days(this.exam);

  final Exam exam;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(examForecastProvider(exam.id));
    final today = ref.watch(todayProvider);
    final (order, limit) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.dailyCap)),
    );
    final counts = (exam.isOn ? forecast?.on : forecast?.off)?.perDay;
    if (counts == null || counts.every((n) => n == 0)) return const SizedBox();
    final tooMany = limit > 0 && counts.any((n) => n > limit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(
          'Reviews a day until the exam',
          style: body(context, size: 14.4, weight: FontWeight.w700),
        ),
        Bars(
          values: counts,
          label: 'Reviews for this exam on each day until it',
          ends: ('Today', formatShortDay(exam.day.addDays(-1), order)),
          describe: (i) =>
              '${i == 0 ? 'Today' : formatShortDay(today.addDays(i), order)}: '
              '${countReviews(counts[i])}',
        ),
        if (tooMany)
          Text(
            'Some days have more than your limit of ${full(limit)} reviews a '
            'day. Raise it in Settings, or the rest comes too late.',
          ),
      ],
    );
  }
}

class _Topics extends ConsumerWidget {
  const _Topics(this.exam, this.topics);

  final Exam exam;
  final List<Topic> topics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(examForecastProvider(exam.id));
    final byTopic =
        (exam.isOn ? forecast?.on : forecast?.off)?.byTopic ?? const {};
    double rank(Topic topic) => byTopic[topic.id] ?? -1;
    final sorted = [...topics]..sort((a, b) => rank(a).compareTo(rank(b)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Topics, weakest first',
          style: body(context, size: 14.4, weight: FontWeight.w700),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final topic in sorted)
              ListRow(
                text: topic.name,
                sub: byTopic[topic.id] == null ? 'not reviewed yet' : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    ExcludeSemantics(
                      child: ProgressBar(byTopic[topic.id] ?? 0, width: 90),
                    ),
                    ColumnText(
                      expectedText(byTopic[topic.id]),
                      among: const ['100%'],
                      atEnd: true,
                    ),
                  ],
                ),
                onTap: () => goTo(context, 'topics', args: topic),
              ),
          ],
        ),
      ],
    );
  }
}
