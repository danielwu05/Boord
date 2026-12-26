import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'save_settings.dart';
import 'setting_seg.dart';

class StudySection extends ConsumerWidget {
  const StudySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (recall, dailyCap, newPerDay) = ref.watch(
      settingsProvider.select((s) => (s.targetRecall, s.dailyCap, s.newPerDay)),
    );
    return Block(
      title: 'Study and reviews',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingSeg(
            label: 'Target recall',
            options: const [(85, '85%'), (90, '90%'), (95, '95%')],
            value: (recall * 100).round(),
            onChanged: (value) => ref.changeSettings(
              'Changed the target recall to $value%',
              (s) => s.copyWith(targetRecall: value / 100),
            ),
          ),
          SettingSeg(
            label: 'Most reviews a day',
            options: const [
              (50, '50'),
              (150, '150'),
              (300, '300'),
              (0, 'No limit'),
            ],
            value: dailyCap,
            onChanged: (value) => ref.changeSettings(
              value == 0
                  ? 'Removed the limit of reviews a day'
                  : 'Changed the most reviews a day to $value',
              (s) => s.copyWith(dailyCap: value),
            ),
          ),
          SettingSeg(
            label: 'New cards a day',
            options: const [(10, '10'), (20, '20'), (40, '40')],
            value: newPerDay,
            onChanged: (value) => ref.changeSettings(
              'Changed the new cards a day to $value',
              (s) => s.copyWith(newPerDay: value),
            ),
          ),
          Text(
            'Higher target recall means shorter gaps and more reviews.',
            style: body(
              context,
              size: 13.6,
              color: BorrdTheme.of(context).mute,
            ),
          ),
        ],
      ),
    );
  }
}
