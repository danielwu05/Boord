import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/nav.dart';
import '../../shell/registry.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'save_settings.dart';

const _descriptions = {
  PlanningStyle.timeline:
      'Your day as time blocks. Study sessions and reviews get a time on the '
      'calendar.',
  PlanningStyle.list:
      'A to-do list for today with no clock times. Classes and other fixed '
      'events show as one line on top.',
  PlanningStyle.both: "Today's list on top, with the timeline below it.",
};

class PlanningSection extends ConsumerWidget {
  const PlanningSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(settingsProvider.select((s) => s.planningStyle));
    return Block(
      title: 'Planning style',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Seg(
            options: [
              for (final MapEntry(:key, :value) in planningNames.entries)
                (key, value),
            ],
            value: style,
            onChanged: (style) => choosePlanningStyle(ref, style),
          ),
          Text(
            _descriptions[style]!,
            style: body(
              context,
              size: 13.6,
              color: BorrdTheme.of(context).mute,
            ),
          ),
          Btn(
            'See it on Today',
            small: true,
            onPressed: () => goTo(context, todayPage),
          ),
        ],
      ),
    );
  }
}
