import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/module.dart';
import '../../shell/nav.dart';
import '../../ui/ui.dart';
import 'sync_section.dart';
import 'sync_state.dart';

/// Syncing has no page of its own: it is set up in the settings.
class SyncModule extends FeatureModule {
  const SyncModule();

  @override
  List<PageDef> get pages => const [];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'sync', title: 'Sync', builder: _today, startsHidden: true),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (ref.watch(syncProvider.select((s) => s.isOn)) &&
        textMatches('Sync now', query))
      SearchHit.run(
        kind: SearchHit.actions,
        title: 'Sync now',
        onOpen: (context) async => unawaited(
          ProviderScope.containerOf(
            context,
            listen: false,
          ).read(syncProvider.notifier).sync(all: true),
        ),
      ),
  ];

  @override
  void wake(WidgetRef ref) => ref.read(syncProvider.notifier).wake();

  @override
  void leave(WidgetRef ref) => ref.read(syncProvider.notifier).wake();

  static Widget _today(BuildContext context) => const SyncBlock();
}

/// Syncing on Today.
class SyncBlock extends ConsumerWidget {
  const SyncBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncProvider);
    void open() => goTo(context, 'settings', args: 'sync');
    if (!state.isOn) {
      return Block(
        title: 'Sync',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Empty('This device does not sync yet.'),
            Btn('Set up sync', small: true, onPressed: open),
          ],
        ),
      );
    }
    return Block(
      title: 'Sync',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          SyncStatusLine(state: state),
          if (state.devices.isNotEmpty) SyncDevices(state: state, most: 3),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                'Sync now',
                small: true,
                onPressed: state.isWorking
                    ? null
                    : () => unawaited(
                        ref.read(syncProvider.notifier).sync(all: true),
                      ),
              ),
              Btn('Settings', small: true, onPressed: open),
            ],
          ),
        ],
      ),
    );
  }
}
