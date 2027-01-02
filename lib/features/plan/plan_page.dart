import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repeats.dart';
import '../../data/repo.dart';
import '../../shell/format.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/tags.dart';
import '../../shell/topic_ticks.dart';
import '../../shell/try_write.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../exam/exam_data.dart';
import '../topics/mastery.dart';
import '../calendar/feeds.dart';
import 'study_plan.dart';

/// What was chosen last, kept while the app runs.
final _setupProvider = NotifierProvider<_Setup, PlanSetup>(_Setup.new);

class _Setup extends Notifier<PlanSetup> {
  @override
  PlanSetup build() => const PlanSetup();

  void set(PlanSetup setup) => state = setup;
}

/// The plan for the chosen setup. Topics that are remembered least come first.
final _planProvider = Provider.autoDispose<StudyPlan>((ref) {
  final setup = ref.watch(_setupProvider);
  final topics = [
    for (final topic in ref.watch(topicsProvider))
      if (setup.topics.contains(topic.id))
        (id: topic.id, recall: ref.watch(masteryProvider(topic.id)) ?? 0),
  ];
  final order = topics.indexed.toList()
    ..sort((a, b) {
      final order = a.$2.recall - b.$2.recall;
      return order != 0 ? order : a.$1 - b.$1;
    });
  final today = ref.watch(todayProvider);
  return StudyPlan.of(
    setup,
    topics: [for (final (_, topic) in order) topic.id],
    events: eventsBetween(
      ref.watch(allEventsProvider),
      today.at(0),
      today.addDays(7 * setup.weeks).at(0),
    ).toList(),
    blocks: ref.watch(scheduleBlocksProvider),
    now: ref.watch(clockProvider).now(),
    until: ref.watch(examsProvider).byId(setup.examId)?.day,
  );
});

/// Turns a goal into study sessions in the user's free time. Opened with an
/// [Exam] it plans for that one.
class PlanPage extends ConsumerStatefulWidget {
  const PlanPage({super.key});

  @override
  ConsumerState<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends ConsumerState<PlanPage> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    var exam = argsOf<Exam>(context);
    if (exam == null && ref.read(_setupProvider).topics.isEmpty) {
      final today = ref.read(todayProvider);
      exam = ref
          .read(examsInOrderProvider)
          .coming
          .where((exam) => exam.day != today && exam.topics.isNotEmpty)
          .firstOrNull;
    }
    if (exam == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) chooseExam(ref, exam);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageTop(
        title: 'Study plan',
        sub: 'Turns a goal into sessions in your free time',
      ),
      const TwoCol(first: _SetupForm(), second: _Result()),
    ],
  );
}

void chooseExam(WidgetRef ref, Exam? exam) {
  final setup = ref.read(_setupProvider);
  final today = ref.read(todayProvider);
  ref
      .read(_setupProvider.notifier)
      .set(
        setup.copyWith(
          examId: () => exam?.id,
          topics: exam == null || exam.topics.isEmpty ? null : {...exam.topics},
          weeks: exam == null
              ? null
              : ((exam.day.diff(today) / 7).ceil()).clamp(1, 4),
        ),
      );
}

class _SetupForm extends ConsumerWidget {
  const _SetupForm();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(_setupProvider);
    void set(PlanSetup setup) => ref.read(_setupProvider.notifier).set(setup);
    final today = ref.watch(todayProvider);
    final exams = [
      for (final exam in ref.watch(examsInOrderProvider).coming)
        if (exam.day != today) exam,
    ];
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final weekdays = [for (var i = 0; i < 7; i++) (weekStart.weekday + i) % 7];
    final tags = ref.watch(tagsProvider);
    return Block(
      title: 'What to plan',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (exams.isNotEmpty)
            Field(
              label: 'For',
              child: Seg<String?>(
                options: [
                  (null, 'No exam'),
                  for (final exam in exams.take(6))
                    (exam.id, '${examName(exam)}, ${daysTo(exam.day, today)}'),
                ],
                value: exams.byId(setup.examId)?.id,
                onChanged: (id) => chooseExam(ref, exams.byId(id)),
              ),
            ),
          Field(
            label: 'Hours a week',
            child: Seg<int>(
              options: [
                for (final hours in const [3, 6, 10, 15]) (hours, '$hours h'),
              ],
              value: setup.hours,
              onChanged: (hours) => set(setup.copyWith(hours: hours)),
            ),
          ),
          Field(
            label: 'Days I can study',
            child: MultiSeg<int>(
              even: true,
              options: [
                for (final day in weekdays)
                  // 5 January 1970 was a Monday.
                  (day, DateFormat('EE').format(DateTime(1970, 1, 5 + day))),
              ],
              values: setup.days,
              onChanged: (days) => set(setup.copyWith(days: days)),
            ),
          ),
          Field(
            label: 'Length of a session',
            child: Seg<int>(
              options: [
                for (final length in const [25, 50, 90])
                  (length, '$length min'),
              ],
              value: setup.length,
              onChanged: (length) => set(setup.copyWith(length: length)),
            ),
          ),
          Field(
            label: 'Best time',
            child: Seg<StudyTime>(
              options: [
                for (final time in StudyTime.values) (time, time.label),
              ],
              value: setup.time,
              onChanged: (time) => set(setup.copyWith(time: time)),
            ),
          ),
          Field(
            label: 'Plan ahead',
            child: Seg<int>(
              options: const [
                (1, '1 week'),
                (2, '2 weeks'),
                (3, '3 weeks'),
                (4, '4 weeks'),
              ],
              value: setup.weeks,
              onChanged: (weeks) => set(setup.copyWith(weeks: weeks)),
            ),
          ),
          if (tags.isNotEmpty)
            Field(
              label: 'Tags for the sessions',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tag in tags)
                    TagPill(
                      tag.name,
                      dotColor: tagColor(tag),
                      selected: setup.tags.contains(tag.id),
                      onTap: () => set(
                        setup.copyWith(
                          tags: setup.tags.contains(tag.id)
                              ? [
                                  for (final id in setup.tags)
                                    if (id != tag.id) id,
                                ]
                              : [...setup.tags, tag.id],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          TopicTicks(
            key: ValueKey(setup.examId),
            label: 'Topics',
            values: setup.topics,
            onChanged: (topics) => set(setup.copyWith(topics: topics)),
          ),
        ],
      ),
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(_setupProvider);
    final plan = ref.watch(_planProvider);
    final topics = ref.watch(topicsProvider);
    final count = topics.where((t) => setup.topics.contains(t.id)).length;
    if (count == 0 || setup.days.isEmpty) {
      return Block(
        title: 'Your plan',
        child: Empty(
          topics.isEmpty
              ? 'Add topics first. They appear when you log a session or add '
                    'cards.'
              : count == 0
              ? 'Choose what to study, and sessions appear here in the free '
                    'time around your calendar.'
              : 'Choose the days on which you can study.',
        ),
      );
    }
    final sessions = plan.sessions;
    final today = ref.watch(todayProvider);
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final byDay = <Day, List<PlannedSession>>{};
    for (final session in sessions) {
      (byDay[Day.of(session.start)] ??= []).add(session);
    }
    final exam = ref.watch(examsProvider).byId(setup.examId);
    final perTopic = sessions.length / count;
    final columns = ScreenSize.of(context) == ScreenSize.phone ? 2 : 3;
    final span = byDay.isEmpty
        ? 1
        : max(1, byDay.keys.last.diff(byDay.keys.first) + 1);
    final numbers = [
      BigNumber(
        value: full(sessions.length),
        label:
            '${sessions.length == 1 ? 'session' : 'sessions'} of '
            '${setup.length} min',
      ),
      BigNumber(
        value: perTopic < 1
            ? '–'
            : '${max(1, (span / max(1, perTopic)).round())} d',
        label: 'between sessions of one topic',
      ),
      BigNumber(
        value: '${(perTopic * 10).floor() / 10}×'.replaceAll('.0×', '×'),
        label: exam == null
            ? 'through every topic'
            : 'through every topic before the exam',
      ),
    ];
    return Block(
      title: 'Your plan',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (var i = 0; i < numbers.length; i += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                for (final number in numbers.skip(i).take(columns))
                  Expanded(child: number),
              ],
            ),
          if (plan.left > 0)
            Semantics(
              liveRegion: true,
              child: Text(
                '${full(plan.left)} '
                '${plan.left == 1 ? 'session does' : 'sessions do'} not fit '
                'in your free time. Add a day, or choose fewer hours.',
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          if (sessions.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Add to calendar',
                primary: true,
                onPressed: () => _add(context, ref, sessions, setup.tags),
              ),
            ),
          for (final MapEntry(key: day, value: list) in byDay.entries)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                Text(
                  day == today ? 'Today' : formatShortDay(day, order),
                  style: body(context, size: 14.4, weight: FontWeight.w700),
                ),
                for (final session in list)
                  ListRow(
                    leading: ColumnText(
                      formatTime(session.start, time24: time24),
                      among: [
                        for (final s in sessions)
                          formatTime(s.start, time24: time24),
                      ],
                    ),
                    text: topics.byId(session.topicId)?.name ?? '',
                  ),
              ],
            ),
          Text(
            'Sessions go around your events and weekly blocks, with a break of '
            '10 minutes between them, and the topics you remember least come '
            'first. When your calendar changes, make a new plan for the rest.',
            style: quiet,
          ),
        ],
      ),
    );
  }

  void _add(
    BuildContext context,
    WidgetRef ref,
    List<PlannedSession> sessions,
    List<String> tags,
  ) {
    final repos = ref.read(reposProvider);
    final topics = ref.read(topicsProvider);
    final what = sessions.length == 1
        ? '1 study session'
        : '${full(sessions.length)} study sessions';
    var added = const <CalEvent>[];
    final saved = tryWrite(context, () {
      added = repos.commit(
        'Added $what to the calendar',
        (batch) => [
          for (final session in sessions)
            batch.save(
              CalEvent(
                id: '',
                title: 'Study ${topics.byId(session.topicId)?.name ?? ''}'
                    .trim(),
                start: session.start,
                end: session.end,
                tags: tags,
              ),
            ),
        ],
      );
    });
    if (!saved) return;
    showUndo(
      context,
      'Added $what to your calendar.',
      () => repos.commit('Removed $what from the calendar', (batch) {
        final repo = repos.of(RecordTypes.calEvent);
        for (final event in added) {
          // One that was changed since stays.
          if (repo.get(event.id) == event) batch.delete(event);
        }
      }),
    );
  }
}
