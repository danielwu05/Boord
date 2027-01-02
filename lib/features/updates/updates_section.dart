import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../core/version.dart';
import '../../data/providers.dart';
import '../../platform/updater.dart';
import '../../shell/format.dart';
import '../../shell/problem.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'update_state.dart';

/// The version of borrd, and newer ones.
class UpdatesSection extends ConsumerWidget {
  const UpdatesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateProvider);
    final controller = ref.read(updateProvider.notifier);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final release = state.release;
    return Block(
      title: 'Updates',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              release == null
                  ? 'This is borrd $appVersion'
                  : 'borrd ${release.version} is here',
              style: body(context, weight: FontWeight.w700),
            ),
          ),
          if (release != null)
            Text(
              [
                'You have $appVersion.',
                if (release.file case final file?) ...[
                  'The download is ${(file.size / 1e6).ceil()} MB.',
                  ref.watch(updaterProvider).next,
                ] else
                  'Get it at $releasesPage',
              ].join(' '),
              style: quiet,
            )
          else
            Text(_checked(ref, state), style: quiet),
          if (state.progress case final progress?) ...[
            ProgressBar(progress, label: 'Download'),
            Text('Downloading, ${(progress * 100).floor()}%', style: quiet),
          ],
          if (state.isInstalling) Text('Installing…', style: quiet),
          if (state.problem case final problem?) Problem(problem),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (state.progress != null)
                Btn('Stop', small: true, onPressed: controller.stop)
              else if (release?.file != null)
                Btn(
                  'Update now',
                  primary: true,
                  small: true,
                  onPressed: state.isBusy
                      ? null
                      : () => unawaited(controller.install()),
                )
              else if (release != null)
                Btn(
                  'Copy the link',
                  small: true,
                  onPressed: () => unawaited(
                    Clipboard.setData(const ClipboardData(text: releasesPage)),
                  ),
                ),
              if (release != null && release.notes.trim().isNotEmpty)
                Btn(
                  "What's new",
                  small: true,
                  onPressed: () => showReleaseNotes(context, release),
                ),
              if (state.progress == null)
                Btn(
                  state.isChecking ? 'Checking…' : 'Check now',
                  small: true,
                  onPressed: state.isBusy
                      ? null
                      : () => unawaited(controller.check()),
                ),
            ],
          ),
          CheckRow(
            value: state.auto,
            text: 'Look for updates by itself',
            sub: 'Asks GitHub once a day. It learns nothing about your data.',
            onChanged: controller.setAuto,
          ),
        ],
      ),
    );
  }

  static String _checked(WidgetRef ref, UpdateState state) {
    final at = state.checkedAt;
    if (at == null) return 'Not checked for updates yet.';
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    final day = Day.of(at);
    final when = day == ref.watch(todayProvider)
        ? 'today'
        : 'on ${formatShortDay(day, order)}';
    return 'There was nothing newer $when at ${formatTime(at, time24: time24)}.';
  }
}

Future<void> showReleaseNotes(BuildContext context, Release release) =>
    showBorrdDialog<void>(
      context,
      title: "What's new in ${release.version}",
      builder: (_) => Text(plainNotes(release.notes)),
    );

/// Markdown without its most common marks, and with lines joined that are only
/// broken for the width of a file.
String plainNotes(String markdown) => markdown
    .replaceAll('\r\n', '\n')
    .replaceAllMapped(RegExp(r'^ *[-*] +', multiLine: true), (_) => '• ')
    .replaceAll(RegExp(r'^#+ +', multiLine: true), '')
    .replaceAll(RegExp(r'\*\*|`'), '')
    .replaceAllMapped(RegExp(r'(\S)\n +(?=\S)'), (m) => '${m[1]} ')
    .trim();
