import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/vault.dart';
import '../../data/sync/webdav.dart';
import '../../platform/web.dart';
import '../../shell/problem.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'sync_state.dart';

Future<void> openSetUpSync(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Set up sync',
  builder: (_) => const _SetUp(),
);

/// Changes the server of a device that syncs already.
Future<void> openSyncServer(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'WebDAV server',
  builder: (_) => const _SetUp(onlyServer: true),
);

Future<void> openJoinSync(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Join with a code',
  builder: (_) => const _Join(),
);

Future<void> openAddDevice(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Add a device',
  builder: (_) => const _AddDevice(),
);

/// Work that a dialog waits for, one at a time, and why it failed.
mixin _Waits<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool isBusy = false;
  String? problem;

  /// Closes the dialog once [work] is done.
  Future<void> run(Future<void> Function(SyncController sync) work) async {
    if (isBusy) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      isBusy = true;
      problem = null;
    });
    String? failed;
    try {
      await work(ref.read(syncProvider.notifier));
    } on SyncException catch (error) {
      failed = error.message;
    } on WebException catch (error) {
      failed = error.message;
    } catch (_) {
      failed = 'Something went wrong. Nothing was changed.';
    }
    if (!mounted) return;
    if (failed == null && (route?.isCurrent ?? false)) return navigator.pop();
    setState(() {
      isBusy = false;
      problem = failed;
    });
  }
}

class _SetUp extends ConsumerStatefulWidget {
  const _SetUp({this.onlyServer = false});

  final bool onlyServer;

  @override
  ConsumerState<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends ConsumerState<_SetUp> with _Waits {
  late bool _withServer = true;
  late String _address = ref.read(syncProvider).serverAddress ?? '';
  String _user = '', _password = '', _passphrase = '', _again = '';

  void _save() {
    final needsServer = widget.onlyServer || _withServer;
    final wrong = switch (null) {
      _ when needsServer && _address.trim().isEmpty =>
        'Type the address of the server.',
      _ when widget.onlyServer => null,
      _ when _passphrase.trim().length < Vault.shortestPassphrase =>
        'The passphrase needs at least ${Vault.shortestPassphrase} characters.',
      _ when _passphrase != _again => 'The two passphrases are not the same.',
      _ => null,
    };
    if (wrong != null) return setState(() => problem = wrong);
    final login = needsServer
        ? WebDavLogin(
            address: _address.trim(),
            user: _user.trim(),
            password: _password,
          )
        : null;
    run(
      (sync) => widget.onlyServer
          ? sync.setServer(login)
          : sync.setUp(_passphrase.trim(), login),
    );
  }

  @override
  Widget build(BuildContext context) {
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final hasServer = ref.watch(
      syncProvider.select((s) => s.serverAddress != null),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (!widget.onlyServer)
          Seg(
            options: const [
              (true, 'Through a server'),
              (false, 'Local network only'),
            ],
            value: _withServer,
            onChanged: (value) => setState(() => _withServer = value),
          ),
        Text(
          widget.onlyServer || _withServer
              ? 'Nextcloud and many other clouds offer WebDAV, and so do many '
                    'home servers. borrd keeps its files in a folder of its own '
                    'there.'
              : 'Your devices find each other when they are in the same network '
                    'and borrd is open on both. You can add a server later.',
          style: note,
        ),
        if (widget.onlyServer || _withServer) ...[
          Field(
            label: 'Address of the folder',
            child: TextInput(
              initialValue: _address,
              hint: 'https://cloud.example.com/remote.php/dav/files/me',
              keyboardType: TextInputType.url,
              onChanged: (text) => _address = text,
            ),
          ),
          Field(
            label: 'User name',
            child: TextInput(onChanged: (text) => _user = text),
          ),
          Field(
            label: 'Password, or an app password',
            child: TextInput(
              obscure: true,
              onChanged: (text) => _password = text,
            ),
          ),
        ],
        if (!widget.onlyServer) ...[
          Field(
            label: 'Passphrase',
            child: TextInput(
              obscure: true,
              onChanged: (text) => _passphrase = text,
            ),
          ),
          Field(
            label: 'The same passphrase again',
            child: TextInput(
              obscure: true,
              onChanged: (text) => _again = text,
              onSubmitted: (_) => _save(),
            ),
          ),
          Text(
            'Everything is encrypted with it before it leaves this device. A '
            'short sentence works well. If borrd is already on this server, '
            'use the passphrase you chose then. Nobody can recover it for you, '
            'so write it down.',
            style: note,
          ),
        ],
        if (problem case final problem?) Problem(problem),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              isBusy
                  ? 'Connecting…'
                  : widget.onlyServer
                  ? 'Use this server'
                  : 'Start syncing',
              primary: true,
              onPressed: isBusy ? null : _save,
            ),
            if (widget.onlyServer && hasServer)
              Btn(
                'Use no server',
                onPressed: isBusy
                    ? null
                    : () => run((sync) => sync.setServer(null)),
              ),
          ],
        ),
      ],
    );
  }
}

class _Join extends ConsumerStatefulWidget {
  const _Join();

  @override
  ConsumerState<_Join> createState() => _JoinState();
}

class _JoinState extends ConsumerState<_Join> with _Waits {
  String _code = '', _address = '';

  void _join() => run((sync) => sync.join(_code, _address));

  @override
  Widget build(BuildContext context) {
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Text(
          'On a device that syncs already, open Settings, Sync, and choose Add '
          'a device. Both have to be in the same network.',
          style: note,
        ),
        Field(
          label: 'Code',
          child: TextInput(
            hint: 'ABCD-EFGH-JKLM',
            autofocus: true,
            onChanged: (text) => _code = text,
            onSubmitted: (_) => _join(),
          ),
        ),
        Field(
          label: 'Address, only if the code alone does not work',
          child: TextInput(
            hint: '192.168.1.20',
            keyboardType: TextInputType.url,
            onChanged: (text) => _address = text,
            onSubmitted: (_) => _join(),
          ),
        ),
        Text(
          'What is on this device already is kept, and goes to the others too.',
          style: note,
        ),
        if (problem case final problem?) Problem(problem),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            isBusy ? 'Looking for the device…' : 'Join',
            primary: true,
            onPressed: isBusy ? null : _join,
          ),
        ),
      ],
    );
  }
}

class _AddDevice extends ConsumerStatefulWidget {
  const _AddDevice();

  @override
  ConsumerState<_AddDevice> createState() => _AddDeviceState();
}

class _AddDeviceState extends ConsumerState<_AddDevice> {
  ({String code, List<String> addresses})? _offer;
  String? _problem, _joined;
  bool _isOver = false;
  Timer? _end;
  late final SyncController _sync = ref.read(syncProvider.notifier);

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() {
      _offer = null;
      _problem = null;
      _isOver = false;
    });
    try {
      final offer = await _sync.offer((name) {
        _end?.cancel();
        if (mounted) setState(() => _joined = name);
      });
      if (!mounted) return _sync.endOffer();
      _end = Timer(SyncController.pairingTime, () {
        if (mounted) setState(() => _isOver = true);
      });
      setState(() => _offer = offer);
    } on SyncException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _problem = 'Something went wrong. Try again.');
    }
  }

  @override
  void dispose() {
    _end?.cancel();
    _sync.endOffer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final offer = _offer;
    final List<Widget> parts;
    if (_joined case final name?) {
      parts = [
        Semantics(
          liveRegion: true,
          child: Text('$name has joined. It gets your data now.'),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Done',
            primary: true,
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ];
    } else if (_problem != null || _isOver) {
      parts = [
        Problem(_problem ?? 'This code is too old now.'),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn('New code', onPressed: _start),
        ),
      ];
    } else if (offer == null) {
      parts = [const Text('Making a code…')];
    } else {
      parts = [
        const Text(
          'On the other device, open Settings, Sync, choose Join with a code, '
          'and type:',
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Semantics(
            label: offer.code.split('').join(' '),
            excludeSemantics: true,
            child: Text(offer.code, style: display(context, size: 30)),
          ),
        ),
        Text(
          offer.addresses.isEmpty
              ? 'This device is in no network now. Connect both to the same one.'
              : 'Both have to be in the same network. If the other one asks for '
                    'an address: ${offer.addresses.join(' or ')}',
          style: note,
        ),
        Text(
          'The code works once, for 10 minutes, while this window is open. '
          'Whoever types it gets all your data.',
          style: note,
        ),
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: parts,
    );
  }
}
