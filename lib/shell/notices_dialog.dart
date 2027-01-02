import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../ui/ui.dart';
import 'format.dart';
import 'module.dart';
import 'nav.dart';
import 'notices.dart';

/// The reminders of today, each with what to do about it.
Future<void> openNotices(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Notifications',
  builder: (_) => const _Notices(),
);

class _Notices extends ConsumerWidget {
  const _Notices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(currentNoticesProvider);
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final hidden = ref.read(hiddenNoticesProvider.notifier);
    void open(String page, [Object? args]) {
      final root = Navigator.of(context, rootNavigator: true);
      root.pop();
      goTo(root.context, page, args: args);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (notices.isEmpty)
          const Empty('Nothing new.')
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final notice in notices)
                ListRow(
                  key: ValueKey(notice.id),
                  text: notice.title,
                  sub:
                      '${notice.text} · '
                      '${formatTime(notice.at, time24: time24)}',
                  onTap: () => open(notice.pageId, notice.args),
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (notice.kind != NoticeKind.events)
                        Btn(
                          'In 1 hour',
                          small: true,
                          onPressed: () =>
                              hidden.hide(notice, const Duration(hours: 1)),
                        ),
                      Btn(
                        'Dismiss',
                        small: true,
                        onPressed: () => hidden.hide(notice),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Choose reminders',
            small: true,
            onPressed: () => open('settings', 'notices'),
          ),
        ),
      ],
    );
  }
}
