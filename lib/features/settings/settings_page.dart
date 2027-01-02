import 'dart:math';

import 'package:flutter/material.dart';

import '../../shell/block_grid.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../ui/ui.dart';
import '../sync/sync_section.dart';
import '../updates/updates_section.dart';
import 'appearance_section.dart';
import 'data_section.dart';
import 'notices_section.dart';
import 'planning_section.dart';
import 'privacy_section.dart';
import 'region_section.dart';
import 'study_section.dart';

/// One block of the settings page.
class SettingsSection {
  const SettingsSection({
    required this.key,
    required this.title,
    required this.builder,
    this.words = const [],
    this.wide = false,
  });

  /// What `goTo(context, 'settings', args: key)` scrolls to.
  final String key;
  final String title;
  final WidgetBuilder builder;

  /// What else search finds it by.
  final List<String> words;

  /// Takes the whole width.
  final bool wide;
}

/// The page's blocks, in order.
const settingsSections = [
  SettingsSection(
    key: 'appearance',
    title: 'Appearance and style',
    words: [
      'Theme',
      'Dark mode',
      'Light mode',
      'Text size',
      'Start page',
      'Open when the computer starts',
      'Autostart',
      'Accent colour',
      'Font',
      'Corners',
    ],
    wide: true,
    builder: _appearance,
  ),
  SettingsSection(
    key: 'region',
    title: 'Name and region',
    words: ['Your name', 'Week starts on', 'Time format', 'Date format'],
    builder: _region,
  ),
  SettingsSection(
    key: 'study',
    title: 'Study and reviews',
    words: ['Target recall', 'Most reviews a day', 'New cards a day'],
    builder: _study,
  ),
  SettingsSection(
    key: 'notices',
    title: 'Notifications',
    words: ['Reminders', 'Quiet hours', 'Bell'],
    builder: _notices,
  ),
  SettingsSection(
    key: 'privacy',
    title: 'Privacy and security',
    words: [
      'App lock',
      'PIN',
      'Fingerprint',
      'Face',
      'Show diary text in previews',
    ],
    builder: _privacy,
  ),
  SettingsSection(
    key: 'sync',
    title: 'Sync',
    words: ['WebDAV', 'Nextcloud', 'Local network', 'Devices', 'Passphrase'],
    builder: _sync,
  ),
  SettingsSection(
    key: 'data',
    title: 'Data',
    words: [
      'Back up everything',
      'Restore a backup',
      'Export everything as Markdown',
      'History',
    ],
    builder: _data,
  ),
  SettingsSection(
    key: 'planning',
    title: 'Planning style',
    words: ['Timeline', "Today's list"],
    builder: _planning,
  ),
  SettingsSection(
    key: 'updates',
    title: 'Updates',
    words: ['Version', 'New version', 'About borrd'],
    builder: _updates,
  ),
];

Widget _appearance(BuildContext context) => const AppearanceSection();
Widget _region(BuildContext context) => const RegionSection();
Widget _study(BuildContext context) => const StudySection();
Widget _notices(BuildContext context) => const NoticesSection();
Widget _privacy(BuildContext context) => const PrivacySection();
Widget _sync(BuildContext context) => const SyncSection();
Widget _data(BuildContext context) => const DataSection();
Widget _planning(BuildContext context) => const PlanningSection();
Widget _updates(BuildContext context) => const UpdatesSection();

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// As high as the shell's round buttons with their margin.
const _besideButtons = 84.0;

class _SettingsPageState extends State<SettingsPage> {
  final _keys = {for (final s in settingsSections) s.key: GlobalKey()};
  String? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wanted = argsOf<String>(context);
    if (wanted == null || wanted == _shown) return;
    _shown = wanted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = _keys[wanted]?.currentContext;
      if (section == null || !section.mounted) return;
      Scrollable.ensureVisible(section);
      // Below the round buttons, which float over the top of the page.
      final position = Scrollable.of(section).position;
      position.jumpTo(
        max(position.minScrollExtent, position.pixels - _besideButtons),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageTop(
        title: 'Settings',
        actions: [
          Btn(
            'History',
            icon: Icons.history_outlined,
            onPressed: () => goTo(context, 'history'),
          ),
        ],
      ),
      LayoutBuilder(
        builder: (context, box) {
          final least = min(
            box.maxWidth,
            MediaQuery.textScalerOf(context).scale(16) * 20,
          );
          final columns =
              ((box.maxWidth + BlockGrid.gap) / (least + BlockGrid.gap))
                  .floor()
                  .clamp(1, 3);
          return BlockGrid(
            columns: columns,
            spans: [for (final s in settingsSections) s.wide ? columns : 1],
            children: [
              for (final s in settingsSections)
                KeyedSubtree(key: _keys[s.key], child: s.builder(context)),
            ],
          );
        },
      ),
    ],
  );
}
