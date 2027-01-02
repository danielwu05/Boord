import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import '../../shell/nav.dart';
import 'update_state.dart';

/// Updates have no page of their own: they are in the settings.
class UpdatesModule extends FeatureModule {
  const UpdatesModule();

  @override
  List<Notice> notices(Ref ref, Day day) {
    final (release, foundAt) = ref.watch(
      updateProvider.select((s) => (s.release, s.foundAt)),
    );
    if (release == null || foundAt == null) return const [];
    if (day != ref.watch(todayProvider)) return const [];
    return [
      Notice(
        // Without a day: dismissed once, it stays away until the next version.
        id: 'update ${release.version}',
        kind: NoticeKind.updates,
        title: 'borrd ${release.version} is here',
        text: release.file == null
            ? 'Open to see where to get it'
            : 'Open to update',
        at: foundAt,
        until: foundAt.add(const Duration(days: 3650)),
        pageId: 'settings',
        args: 'updates',
      ),
    ];
  }

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Check for updates', query))
      SearchHit.run(
        kind: SearchHit.actions,
        title: 'Check for updates',
        onOpen: (context) {
          unawaited(
            ProviderScope.containerOf(
              context,
              listen: false,
            ).read(updateProvider.notifier).check(),
          );
          goTo(context, 'settings', args: 'updates');
        },
      ),
  ];

  @override
  void wake(WidgetRef ref) => ref.read(updateProvider.notifier).wake();
}
