import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/mail_server.dart';
import '../../shell/confirm.dart';
import '../../shell/problem.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'mail_state.dart';

/// The IMAP servers of big providers, by the end of the address.
const _servers = {
  'gmail.com': 'imap.gmail.com',
  'googlemail.com': 'imap.gmail.com',
  'icloud.com': 'imap.mail.me.com',
  'me.com': 'imap.mail.me.com',
  'mac.com': 'imap.mail.me.com',
  'aol.com': 'imap.aol.com',
  'fastmail.com': 'imap.fastmail.com',
  'gmx.com': 'imap.gmx.com',
  'gmx.net': 'imap.gmx.net',
  'gmx.de': 'imap.gmx.net',
  'web.de': 'imap.web.de',
  'zoho.com': 'imap.zoho.com',
  'yandex.com': 'imap.yandex.com',
};

String _domain(String address) =>
    address.contains('@') ? address.split('@').last.trim().toLowerCase() : '';

/// The mail server that [address] most likely has, or empty.
String serverFor(String address) {
  final domain = _domain(address);
  if (!domain.contains('.')) return '';
  if (domain.startsWith('yahoo.') || domain.startsWith('ymail.')) {
    return 'imap.mail.yahoo.com';
  }
  return _servers[domain] ?? 'imap.$domain';
}

/// What to know before typing the password of [address], or null.
String? passwordHint(String address) {
  final domain = _domain(address);
  if (domain == 'gmail.com' || domain == 'googlemail.com') {
    return 'Gmail needs an app password instead of your normal one. Turn on '
        '2-Step Verification, then make one at '
        'myaccount.google.com/apppasswords.';
  }
  if (const {'icloud.com', 'me.com', 'mac.com'}.contains(domain)) {
    return 'iCloud needs an app-specific password. Make one at '
        'account.apple.com, under Sign-In and Security.';
  }
  if (domain.startsWith('yahoo.') || domain == 'aol.com') {
    return 'This provider needs an app password. Make one in the security '
        'settings of your account.';
  }
  if (RegExp(r'^(outlook|hotmail|live|msn)\.').hasMatch(domain)) {
    return 'Microsoft only lets apps in through its own sign-in page, which '
        'borrd does not have yet. This account will most likely be refused.';
  }
  return null;
}

/// Asks for a mail account and adds it.
Future<void> addMailAccount(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Add a mail account',
  builder: (_) => const _Account(null),
);

/// Changes the password of [account] on this device, or removes it.
Future<void> editMailAccount(BuildContext context, MailAccount account) =>
    showBorrdDialog<void>(
      context,
      title: account.address,
      builder: (_) => _Account(account),
    );

/// All accounts, to choose the one to edit.
Future<void> showMailAccounts(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Mail accounts',
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final locked = ref.watch(mailProvider.select((s) => s.locked));
      final problems = ref.watch(mailProvider.select((s) => s.problems));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final account in ref.watch(mailAccountsProvider))
                ListRow(
                  key: ValueKey(account.id),
                  text: account.address,
                  sub: locked.contains(account.id)
                      ? 'Needs its password here'
                      : problems[account.id] ?? account.host,
                  onTap: () => editMailAccount(context, account),
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Add an account',
              primary: true,
              onPressed: () => addMailAccount(context),
            ),
          ),
        ],
      );
    },
  ),
);

class _Account extends ConsumerStatefulWidget {
  const _Account(this.account);

  final MailAccount? account;

  @override
  ConsumerState<_Account> createState() => _AccountState();
}

class _AccountState extends ConsumerState<_Account> {
  final _host = TextEditingController();
  String _address = '', _user = '', _password = '', _port = '993';
  bool _startTls = false, _more = false, _busy = false, _typedHost = false;
  String? _problem;

  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  void _setAddress(String text) => setState(() {
    _address = text.trim();
    if (!_typedHost) _host.text = serverFor(_address);
  });

  Future<void> _save() async {
    final account = widget.account;
    final port = int.tryParse(_port.trim());
    final host = _host.text.trim();
    final problem = switch (account) {
      _ when _password.isEmpty => 'Type the password.',
      _? => null,
      _ when !RegExp(r'^\S+@\S+\.\S+$').hasMatch(_address) =>
        'Type the whole address, such as name@example.com.',
      _ when host.isEmpty || host.contains(RegExp(r'[\s/]')) =>
        'Type the name of the mail server, such as imap.example.com.',
      _ when port == null || port < 1 || port > 65535 =>
        'The port is a number, mostly 993.',
      _ => null,
    };
    setState(() {
      _problem = problem;
      _busy = problem == null;
      _more = _more || (problem?.contains('server') ?? false);
    });
    if (problem != null) return;
    final mail = ref.read(mailProvider.notifier);
    String? failed;
    try {
      if (account != null) {
        await mail.setPassword(account, _password);
      } else {
        await mail.add(
          MailAccount(
            id: '',
            address: _address,
            user: _user.trim().isEmpty ? _address : _user.trim(),
            host: host,
            port: port!,
            startTls: _startTls,
          ),
          // App passwords are shown in groups of four letters.
          host == 'imap.gmail.com' ? _password.replaceAll(' ', '') : _password,
        );
      }
    } on MailException catch (error) {
      failed = error.message;
    } catch (error) {
      failed = 'The account could not be saved. $error';
    }
    if (!mounted) return;
    if (failed == null) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _problem = failed;
    });
  }

  Future<void> _remove(MailAccount account) async {
    final sure = await confirm(
      context,
      title: 'Remove ${account.address}?',
      text:
          'Its mail is no longer shown in borrd, on all your devices. Nothing '
          'is deleted from the mail server.',
      action: 'Remove',
    );
    if (!sure || !mounted) return;
    try {
      await ref.read(mailProvider.notifier).removeAccount(account);
    } catch (error) {
      if (mounted) setState(() => _problem = 'It was not removed. $error');
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final account = widget.account;
    final hint = passwordHint(account?.address ?? _address);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (account == null)
          Field(
            label: 'Email address',
            child: TextInput(
              hint: 'name@example.com',
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              onChanged: _setAddress,
            ),
          ),
        if (hint != null) Text(hint, style: note),
        Field(
          label: account == null ? 'Password' : 'New password',
          child: TextInput(
            obscure: true,
            onChanged: (text) => _password = text,
            onSubmitted: (_) => _busy ? null : _save(),
          ),
        ),
        if (account == null && _more) ...[
          Field(
            label: 'Mail server (IMAP)',
            child: TextInput(
              controller: _host,
              hint: 'imap.example.com',
              keyboardType: TextInputType.url,
              onChanged: (_) => _typedHost = true,
            ),
          ),
          Seg(
            options: const [(false, 'TLS'), (true, 'STARTTLS')],
            value: _startTls,
            onChanged: (on) => setState(() {
              _startTls = on;
              _port = on ? '143' : '993';
            }),
          ),
          Field(
            label: 'Port',
            child: TextInput(
              key: ValueKey(_startTls),
              initialValue: _port,
              keyboardType: TextInputType.number,
              onChanged: (text) => _port = text,
            ),
          ),
          Field(
            label: 'User name, if it is not the address',
            child: TextInput(
              initialValue: _user,
              onChanged: (text) => _user = text,
            ),
          ),
        ],
        // One of the two, so that the buttons stay where they are.
        if (_problem case final problem?)
          Problem(problem)
        else
          Text(
            'The password is kept in the secure storage of this device. borrd '
            'talks to your mail server directly. Your other devices get the '
            'account, but ask for the password themselves.',
            style: note,
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              _busy
                  ? 'Connecting…'
                  : account == null
                  ? 'Add the account'
                  : 'Save',
              primary: true,
              onPressed: _busy ? null : _save,
            ),
            if (account == null)
              Btn(
                _more ? 'Hide the server' : 'Server settings',
                onPressed: () => setState(() => _more = !_more),
              )
            else
              Btn(
                'Remove the account',
                onPressed: _busy ? null : () => _remove(account),
              ),
          ],
        ),
      ],
    );
  }
}
