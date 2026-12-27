import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/lock_controller.dart';
import '../../shell/lock_panel.dart';
import '../../shell/lock_providers.dart';
import '../../ui/ui.dart';

enum PinTask {
  set('Set a PIN', 'Set PIN'),
  change('Change the PIN', 'Change PIN'),
  remove('Turn off the app lock', 'Turn off');

  const PinTask(this.title, this.action);

  final String title, action;
}

/// Sets, changes or removes the PIN. True when that was done.
Future<bool> showPinDialog(BuildContext context, PinTask task) async =>
    await showBorrdDialog<bool>(
      context,
      title: task.title,
      builder: (_) => _PinForm(task),
    ) ??
    false;

class _PinForm extends ConsumerStatefulWidget {
  const _PinForm(this.task);

  final PinTask task;

  @override
  ConsumerState<_PinForm> createState() => _PinFormState();
}

class _PinFormState extends ConsumerState<_PinForm> {
  late final LockController _lock = ref.read(lockProvider);
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  final _newFocus = FocusNode();
  final _againFocus = FocusNode();
  bool _biometrics = false;
  bool _busy = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    ref.read(biometricsProvider).available().then((available) {
      if (mounted) setState(() => _biometrics = available);
    });
  }

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _again.dispose();
    _newFocus.dispose();
    _againFocus.dispose();
    super.dispose();
  }

  /// An unreadable PIN cannot be compared with, so only biometrics are left.
  bool get _asksCurrent => widget.task != PinTask.set && _lock.problem == null;

  bool get _asksNew => widget.task != PinTask.remove;

  Future<void> _submit() async {
    if (_busy) return;
    if (_asksNew && _new.text != _again.text) {
      setState(() => _message = 'The two new PINs are different.');
      return;
    }
    final current = _asksCurrent ? _current.text : '';
    setState(() {
      _busy = true;
      _message = '';
    });
    final result = await _lock.setPin(
      _asksNew ? _new.text : null,
      currentPin: current.isEmpty ? null : current,
    );
    if (!mounted) return;
    if (result.ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _message = result.failure == LockFailure.cancelled ? '' : result.message;
      if (result.failure == LockFailure.wrongPin) _current.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget pin(
      String label,
      TextEditingController text, {
      String? hint,
      FocusNode? focus,
      FocusNode? next,
      bool first = false,
    }) => Field(
      label: label,
      child: TextInput(
        controller: text,
        focusNode: focus,
        hint: hint,
        obscure: true,
        autofocus: first,
        keyboardType: TextInputType.number,
        onSubmitted: (_) => next == null ? _submit() : next.requestFocus(),
      ),
    );

    return LockWait(
      builder: (context, wait) {
        final waiting = _asksCurrent && wait > Duration.zero;
        final message = waiting ? 'Too many wrong PINs.' : _message;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            if (widget.task == PinTask.set)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Choose 4 digits that you will remember. A forgotten PIN '
                  'cannot be recovered, and borrd can only replace it after '
                  'your fingerprint or face, where your device has that. Make '
                  'a backup first, under Data in Settings.',
                ),
              ),
            if (_asksCurrent)
              pin(
                'Current PIN',
                _current,
                hint: _biometrics
                    ? 'Leave empty to use your fingerprint or face'
                    : null,
                next: _asksNew ? _newFocus : null,
                first: true,
              ),
            if (_asksNew) ...[
              pin(
                'New PIN, 4 digits',
                _new,
                focus: _newFocus,
                next: _againFocus,
                first: !_asksCurrent,
              ),
              pin('New PIN again', _again, focus: _againFocus),
            ],
            if (message.isNotEmpty)
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(message),
              ),
            if (waiting) Text('Try again in ${waitText(wait)}'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Btn(
                  widget.task.action,
                  primary: true,
                  onPressed: _busy || (waiting && !_biometrics)
                      ? null
                      : _submit,
                ),
                Btn('Cancel', onPressed: () => Navigator.pop(context, false)),
              ],
            ),
          ],
        );
      },
    );
  }
}
