import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import '../../shell/nav.dart';
import '../../ui/ui.dart';
import 'mail_list.dart';
import 'mail_page.dart';
import 'mail_state.dart';

class MailModule extends FeatureModule {
  const MailModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'mail',
      title: 'Mail',
      icon: Icons.mail_outline,
      group: NavGroup.plan,
      builder: _page,
      scrolls: false,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'mail', title: 'Mail', builder: _today, startsHidden: true),
  ];

  @override
  List<Notice> notices(Ref ref, Day day) {
    if (day != ref.watch(todayProvider)) return const [];
    final items = ref.watch(mailProvider.select((s) => s.items));
    return [
      for (final item
          in items
              .where((item) => item.foundAt != null && !item.head.seen)
              .take(20))
        Notice(
          id: 'mail ${item.key}',
          kind: NoticeKind.mail,
          title: mailSender(item),
          text: mailSubject(item),
          at: item.foundAt!,
          until: item.foundAt!.add(const Duration(days: 1)),
          pageId: 'mail',
          args: item.key,
        ),
    ];
  }

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Add a mail account', query))
      const SearchHit.action(
        title: 'Add a mail account',
        pageId: 'mail',
        args: 'add',
      ),
    if (query.isNotEmpty)
      for (final item in MailFilter(
        text: query,
      ).of(ref.watch(mailProvider.select((s) => s.items)), const {}).take(20))
        SearchHit(
          kind: 'Mail',
          title: mailSubject(item),
          sub: mailSender(item),
          pageId: 'mail',
          args: item.key,
        ),
  ];

  @override
  void wake(WidgetRef ref) => ref.read(mailProvider.notifier).wake();

  static Widget _page(BuildContext context) => const MailPage();

  static Widget _today(BuildContext context) => const MailToday();
}

/// Unread mail on Today.
class MailToday extends ConsumerWidget {
  const MailToday({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(mailAccountsProvider);
    final state = ref.watch(mailProvider);
    final unread = const MailFilter(unread: true).of(state.items, const {});
    return Block(
      title: 'Mail',
      trailing: accounts.isEmpty ? null : Text('${unread.length} unread'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accounts.isEmpty)
            const Empty('Add your mail accounts to see new mail here.')
          else if (unread.isEmpty)
            const Empty('Nothing unread.'),
          for (final item in unread.take(4))
            MailRow(
              item,
              key: ValueKey(item.key),
              onTap: () => goTo(context, 'mail', args: item.key),
            ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              accounts.isEmpty ? 'Add an account' : 'Open the inbox',
              small: true,
              onPressed: () =>
                  goTo(context, 'mail', args: accounts.isEmpty ? 'add' : null),
            ),
          ),
        ],
      ),
    );
  }
}
