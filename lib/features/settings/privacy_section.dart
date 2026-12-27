import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/lock_controller.dart';
import '../../shell/lock_panel.dart';
import '../../shell/lock_providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'pin_dialog.dart';
import 'save_settings.dart';
import 'setting_seg.dart';

class PrivacySection extends ConsumerStatefulWidget {
  const PrivacySection({super.key});

  @override
  ConsumerState<PrivacySection> createState() => _PrivacySectionState();
}

class _PrivacySectionState extends ConsumerState<PrivacySection> {
  bool _biometrics = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    ref.read(biometricsProvider).available().then((available) {
      if (mounted) setState(() => _biometrics = available);
    });
  }

  /// Runs [change] once nothing is locked, since the lock's own settings must
  /// not be a way around it.
  Future<void> _change(Future<LockResult?> Function() change) async {
    if (!await askToUnlock(context) || !mounted) return;
    final result = await change();
    if (!mounted) return;
    setState(() => _message = result?.message ?? '');
  }

  Future<void> _openDialog(PinTask task) => _change(() async {
    await showPinDialog(context, task);
    return null;
  });

  @override
  Widget build(BuildContext context) {
    final previews = ref.watch(settingsProvider.select((s) => s.diaryPreviews));
    final lock = ref.watch(lockProvider);
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Block(
      title: 'Privacy and security',
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CheckRow(
              value: lock.hasPin,
              text: 'App lock',
              sub: _biometrics ? 'Fingerprint, face or PIN' : 'PIN',
              onChanged: (on) => _openDialog(on ? PinTask.set : PinTask.remove),
            ),
            if (lock.hasPin) ..._lockSettings(lock),
            for (final text in [?lock.problem, _message])
              if (text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(text),
                  ),
                ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'The PIN keeps other people out of borrd on this device. It '
                'does not encrypt your data: someone who can open the files on '
                'this device can still read it.',
                style: note,
              ),
            ),
            CheckRow(
              value: previews,
              text: 'Show diary text in previews',
              sub: 'On Today, in search and in the history',
              onChanged: (on) => ref.changeSettings(
                on
                    ? 'Turned on diary text in previews'
                    : 'Turned off diary text in previews',
                (s) => s.copyWith(diaryPreviews: on),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _lockSettings(LockController lock) => [
    const SizedBox(height: 6),
    SettingSeg(
      label: 'What to lock',
      options: const [
        (LockScope.app, 'Whole app'),
        (LockScope.diary, 'Diary only'),
      ],
      value: lock.scope,
      onChanged: (scope) => _change(() => lock.setScope(scope)),
    ),
    SettingSeg(
      label: 'Lock again when you leave borrd',
      options: const [
        (RelockDelay.none, 'Right away'),
        (RelockDelay.oneMinute, 'After 1 min'),
        (RelockDelay.fiveMinutes, 'After 5 min'),
      ],
      value: lock.relockDelay,
      onChanged: (delay) => _change(() => lock.setRelockDelay(delay)),
    ),
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        relockText(lock.relockDelay),
        style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
      ),
    ),
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn(
            'Change PIN',
            small: true,
            onPressed: () => _openDialog(PinTask.change),
          ),
          Btn(
            lock.scope == LockScope.diary ? 'Lock the diary now' : 'Lock now',
            small: true,
            onPressed: lock.isLocked ? null : lock.lockNow,
          ),
        ],
      ),
    ),
  ];
}
