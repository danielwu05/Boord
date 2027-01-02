import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../platform/system_notices.dart';
import '../../shell/format.dart';
import '../../shell/module.dart' show allDayHour;
import '../../shell/notices.dart';
import '../../shell/problem.dart';
import '../../ui/ui.dart';
import 'save_settings.dart';

class NoticesSection extends ConsumerStatefulWidget {
  const NoticesSection({super.key});

  @override
  ConsumerState<NoticesSection> createState() => _NoticesSectionState();
}

class _NoticesSectionState extends ConsumerState<NoticesSection> {
  bool _refused = false;

  Future<void> _turn(bool on) async {
    final worked = await ref.read(sendsNoticesProvider.notifier).turn(on);
    if (mounted) setState(() => _refused = !worked);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    String hour(int hour) =>
        formatTime(DateTime(2000, 1, 1, hour), time24: s.time24);
    Widget kind(
      String name,
      String? sub,
      bool value,
      Settings Function(Settings s, bool on) change,
    ) => CheckRow(
      value: value,
      text: name,
      sub: sub,
      onChanged: (on) => ref.changeSettings(
        'Turned ${on ? 'on' : 'off'} the setting "$name"',
        (s) => change(s, on),
      ),
    );
    return Block(
      title: 'Notifications',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckRow(
            value: ref.watch(sendsNoticesProvider),
            text: 'Notifications on this device',
            sub: ref.watch(systemNoticesProvider).canSchedule
                ? 'They also come while borrd is closed, without internet'
                : 'They come while borrd is open',
            onChanged: _turn,
          ),
          if (_refused)
            const Problem(
              'The system does not allow notifications from borrd. You can '
              'change that in the settings of your device.',
            ),
          kind(
            'Reviews due',
            'Once a day, when your review window starts, or at '
                '${hour(17)}',
            s.notifyReviews,
            (s, on) => s.copyWith(notifyReviews: on),
          ),
          kind(
            'Events',
            '10 minutes before, or at ${hour(allDayHour)} when they last all day',
            s.notifyEvents,
            (s, on) => s.copyWith(notifyEvents: on),
          ),
          kind(
            'Exams',
            '7, 3 and 1 days before, and on the day',
            s.notifyExams,
            (s, on) => s.copyWith(notifyExams: on),
          ),
          kind(
            'Habits that are left',
            'At ${hour(20)}',
            s.notifyHabits,
            (s, on) => s.copyWith(notifyHabits: on),
          ),
          kind(
            'Diary',
            'At ${hour(21)}, on days without an entry',
            s.notifyDiary,
            (s, on) => s.copyWith(notifyDiary: on),
          ),
          kind(
            'New mail',
            'While borrd is open, for the accounts on the mail page',
            s.notifyMail,
            (s, on) => s.copyWith(notifyMail: on),
          ),
          kind(
            'Quiet hours',
            'No sound from ${hour(quietFrom)} to ${hour(quietTo)}',
            s.quietHours,
            (s, on) => s.copyWith(quietHours: on),
          ),
        ],
      ),
    );
  }
}
