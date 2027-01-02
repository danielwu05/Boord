import 'dart:async';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/mail_cache.dart';
import '../../platform/mail_server.dart';
import '../../shell/edit_tags.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/problem.dart';
import '../../shell/tags.dart';
import '../../ui/ui.dart';
import 'account_dialog.dart';
import 'mail_list.dart';
import 'mail_state.dart';
import 'mail_view.dart';

/// The inboxes of all accounts in one list. Opened with the key of an email it
/// shows that one, and with the word `add` it asks for an account.
class MailPage extends ConsumerStatefulWidget {
  const MailPage({super.key});

  @override
  ConsumerState<MailPage> createState() => _MailPageState();
}

class _MailPageState extends ConsumerState<MailPage> {
  MailFilter _filter = const MailFilter();
  final _text = TextEditingController();
  String? _open, _problem;
  bool _started = false, _busy = false, _atEnd = false;

  /// From here on there is room for the list and an email beside it.
  static const _wide = 820.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final args = argsOf<String>(context);
    if (args == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (args == 'add') {
        unawaited(addMailAccount(context));
      } else {
        _show(args);
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _show(String key) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.size.width >= _wide) {
      setState(() => _open = key);
    } else {
      unawaited(openMail(context, key));
    }
  }

  void _set(MailFilter filter) => setState(() {
    _filter = filter;
    _atEnd = false;
  });

  Iterable<String> get _accounts => _filter.accounts.isEmpty
      ? ref.read(mailAccountsProvider).map((account) => account.id)
      : _filter.accounts;

  Future<void> _run(Future<void> Function(MailBoxes mail) work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await work(ref.read(mailProvider.notifier));
    } on MailException catch (error) {
      problem = error.message;
    } catch (error) {
      problem = 'That did not work. $error';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  void _typed(String text) {
    ref.read(mailProvider.notifier).endSearch();
    _set(_filter.copyWith(text: text));
  }

  static Set<String> _toggled(Set<String> all, String one) =>
      all.contains(one) ? all.difference({one}) : {...all, one};

  Widget _top(List<MailAccount> accounts, MailState state) {
    final tags = ref.watch(tagsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Mail',
          sub: switch (state.unread) {
            _ when accounts.isEmpty => 'All your inboxes in one place',
            0 => 'Nothing unread',
            1 => '1 unread email',
            final n => '$n unread emails',
          },
          actions: [
            if (accounts.isEmpty)
              Btn(
                'Account',
                icon: Icons.add,
                primary: true,
                onPressed: () => addMailAccount(context),
              )
            else ...[
              Btn('Accounts', onPressed: () => showMailAccounts(context)),
              Btn(
                state.busy > 0 ? 'Looking…' : 'Get mail',
                primary: true,
                onPressed: state.busy > 0
                    ? null
                    : () => unawaited(ref.read(mailProvider.notifier).check()),
              ),
            ],
          ],
        ),
        for (final account in accounts)
          if (state.locked.contains(account.id))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Problem('${account.address}: ${state.problems[account.id]}'),
                  Btn(
                    'Type the password',
                    small: true,
                    onPressed: () => editMailAccount(context, account),
                  ),
                ],
              ),
            )
          else if (state.problems[account.id] case final problem?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Problem('${account.address}: $problem'),
            ),
        if (_problem case final problem?) Problem(problem),
        if (accounts.isNotEmpty) ...[
          TextInput(
            controller: _text,
            hint: 'Search by sender or subject',
            onChanged: _typed,
            onSubmitted: (_) => _searchServers(),
          ),
          const SizedBox(height: 10),
          Semantics(
            label: 'Show',
            container: true,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (accounts.length > 1)
                  for (final account in accounts)
                    TagPill(
                      account.address,
                      selected: _filter.accounts.contains(account.id),
                      onTap: () => _set(
                        _filter.copyWith(
                          accounts: _toggled(_filter.accounts, account.id),
                        ),
                      ),
                    ),
                TagPill(
                  'Unread',
                  selected: _filter.unread,
                  onTap: () => _set(_filter.copyWith(unread: !_filter.unread)),
                ),
                TagPill(
                  'Flagged',
                  selected: _filter.flagged,
                  onTap: () =>
                      _set(_filter.copyWith(flagged: !_filter.flagged)),
                ),
                for (final tag in tags)
                  TagPill(
                    tag.name,
                    dotColor: tagColor(tag),
                    selected: _filter.tags.contains(tag.id),
                    onTap: () => _set(
                      _filter.copyWith(tags: _toggled(_filter.tags, tag.id)),
                    ),
                  ),
                const EditTagsPill(),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  void _searchServers() {
    final text = _filter.text.trim();
    if (text.isEmpty) return;
    unawaited(_run((mail) => mail.search(text, _accounts)));
  }

  Widget _end(MailState state, bool none) {
    final searches = _filter.text.trim().isNotEmpty;
    final button = searches
        ? state.found != null
              ? null
              : Btn(
                  _busy ? 'Searching…' : 'Search the whole inbox',
                  onPressed: _busy ? null : _searchServers,
                )
        : _atEnd
        ? null
        : Btn(
            _busy ? 'Getting more…' : 'Get older mail',
            onPressed: _busy
                ? null
                : () => _run((mail) async {
                    final count = await mail.older(_accounts);
                    if (mounted && count == 0) setState(() => _atEnd = true);
                  }),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        spacing: 10,
        children: [
          if (none)
            Empty(
              state.items.isEmpty && state.busy > 0
                  ? 'Getting your mail…'
                  : 'No emails here.',
            ),
          ?button,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(mailAccountsProvider);
    final state = ref.watch(mailProvider);
    final top = _top(accounts, state);
    if (accounts.isEmpty) {
      return ListView(
        children: [
          top,
          const Block(
            title: 'Your mail in borrd',
            child: Empty(
              'Add as many accounts as you like, from any provider that offers '
              'IMAP. They all come together in one inbox, where you can tag '
              'emails and turn them into events and tasks.',
            ),
          ),
        ],
      );
    }
    final found = state.found;
    final shown = _filter.of(
      found ?? state.items,
      ref.watch(mailTagsProvider),
      withText: found == null,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _wide;
        Widget row(MailItem item) => MailRow(
          item,
          key: ValueKey(item.key),
          selected: wide && item.key == _open,
          onTap: () => _show(item.key),
        );
        if (!wide) {
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: pageEnd),
            itemCount: shown.length + 2,
            itemBuilder: (context, i) => i == 0
                ? top
                : i <= shown.length
                ? row(shown[i - 1])
                : _end(state, shown.isEmpty),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 24,
                children: [
                  SizedBox(
                    width: (box.maxWidth * 0.36).clamp(300, 420),
                    child: ListView.builder(
                      padding: const EdgeInsets.only(bottom: pageEnd),
                      itemCount: shown.length + 1,
                      itemBuilder: (context, i) => i < shown.length
                          ? row(shown[i])
                          : _end(state, shown.isEmpty),
                    ),
                  ),
                  Expanded(
                    child: switch (_open) {
                      final open? when state.byKey(open) != null => MailView(
                        key: ValueKey(open),
                        mail: open,
                      ),
                      _ => const Center(child: Empty('Choose an email.')),
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
