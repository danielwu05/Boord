import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/sync/vault.dart';
import '../../shell/confirm.dart';
import '../../shell/lock_providers.dart';
import '../../shell/problem.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'sync_dialogs.dart';
import 'sync_state.dart';
import 'sync_text.dart';

/// Syncing in the settings.
class SyncSection extends ConsumerStatefulWidget {
  const SyncSection({super.key});

  @override
  ConsumerState<SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends ConsumerState<SyncSection> {
  String? _problem;

  Future<void> _stop() async {
    final sure = await confirm(
      context,
      title: 'Stop syncing?',
      text:
          'This device keeps all its data but no longer sends or gets changes. '
          'The other devices go on. What is on the server stays there.',
      action: 'Stop syncing',
    );
    if (!sure || !mounted) return;
    String? problem;
    try {
      await ref.read(syncProvider.notifier).stop();
    } on SyncException catch (error) {
      problem = error.message;
    }
    if (mounted) setState(() => _problem = problem);
  }

  /// The diary is among what the other device gets.
  Future<void> _add() async {
    if (await askToUnlock(context) && mounted) await openAddDevice(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(syncProvider);
    final sync = ref.read(syncProvider.notifier);
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Block(
      title: 'Sync',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (!state.isOn) ...[
            Text(
              'Keep several devices alike, through a server of yours, the '
              'local network, or both. Everything is encrypted before it '
              'leaves the device, so nobody else can read it.',
              style: note,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Btn('Set up sync', onPressed: () => openSetUpSync(context)),
                Btn('Join with a code', onPressed: () => openJoinSync(context)),
              ],
            ),
          ] else ...[
            SyncStatusLine(state: state),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Btn(
                  'Sync now',
                  primary: true,
                  onPressed: state.isWorking
                      ? null
                      : () => unawaited(sync.sync(all: true)),
                ),
                Btn('Add a device', onPressed: _add),
              ],
            ),
            Field(
              label: 'Name of this device',
              child: TextInput(
                key: ValueKey(state.isOn),
                initialValue: state.name,
                onChanged: sync.rename,
              ),
            ),
            if (state.devices.isNotEmpty) SyncDevices(state: state),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListRow(
                  text: 'WebDAV server',
                  sub: state.serverAddress ?? 'None',
                  trailing: Btn(
                    state.serverAddress == null ? 'Add' : 'Change',
                    small: true,
                    onPressed: () => openSyncServer(context),
                  ),
                ),
                CheckRow(
                  value: state.lan,
                  text: 'Sync in the local network',
                  sub: 'Directly with devices that have borrd open',
                  onChanged: sync.setLan,
                ),
                CheckRow(
                  value: state.auto,
                  text: 'Sync by itself',
                  sub:
                      'When borrd opens, soon after a change, and when you '
                      'leave it',
                  onChanged: sync.setAuto,
                ),
              ],
            ),
            if (_problem case final problem?) Problem(problem),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Stop syncing on this device',
                small: true,
                onPressed: _stop,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// When it synced last, and why it failed since.
class SyncStatusLine extends ConsumerWidget {
  const SyncStatusLine({super.key, required this.state});

  final SyncState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    container: true,
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          syncStatus(
            state,
            ref.watch(settingsProvider),
            ref.watch(clockProvider).now(),
          ),
          style: body(context, weight: FontWeight.w600),
        ),
        if (state.problem case final problem? when !state.isWorking)
          Text(
            problem,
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

class SyncDevices extends ConsumerWidget {
  const SyncDevices({super.key, required this.state, this.most});

  final SyncState state;

  /// The most to list.
  final int? most;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final now = ref.watch(clockProvider).now();
    final shown = state.devices.take(most ?? state.devices.length).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final device in shown)
          ListRow(
            text: device.info.name,
            sub: 'Synced ${syncTime(device.info.at, settings, now)}',
            trailing: Wrap(
              spacing: 6,
              children: [
                if (device.byServer) const ChipLabel('Server'),
                if (device.byLan) const ChipLabel('Network'),
              ],
            ),
          ),
        if (state.devices.length > shown.length)
          MoreLine(state.devices.length - shown.length),
      ],
    );
  }
}
