import 'dart:async';

import 'package:flutter/material.dart' show Icons, SelectionArea;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/app_switcher.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'lock_controller.dart';
import 'lock_providers.dart';

/// Everything needed to unlock: biometrics, the PIN pad, or why the PIN cannot
/// be checked.
///
/// Biometrics are offered once by themselves, and again each time the user
/// comes back to the app.
class LockPanel extends ConsumerStatefulWidget {
  const LockPanel({super.key, this.onUnlocked});

  final VoidCallback? onUnlocked;

  @override
  ConsumerState<LockPanel> createState() => _LockPanelState();
}

class _LockPanelState extends ConsumerState<LockPanel> {
  static const _length = 4;

  late final LockController _lock = ref.read(lockProvider);
  late final AppLifecycleListener _lifecycle;
  final _keys = FocusNode(debugLabel: 'PIN');

  String _pin = '';
  String _message = '';
  bool _checking = false;

  bool _biometrics = false;
  bool _offered = false;
  bool _prompting = false;
  String? _resetPath;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        // The prompt itself can hide the app. That is not a new visit.
        if (!_prompting) _offered = false;
        // Whoever comes back starts afresh, and not after someone's digits.
        setState(() => _pin = _message = '');
      },
      onShow: _offerBiometrics,
    );
    _offerBiometrics();
    _findResetPath();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _keys.dispose();
    super.dispose();
  }

  Future<void> _offerBiometrics() async {
    final available = await ref.read(biometricsProvider).available();
    if (!mounted) return;
    setState(() => _biometrics = available);
    final visible = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    };
    if (!available || _offered || !visible) return;
    _offered = true;
    await _useBiometrics();
  }

  Future<void> _findResetPath() async {
    final path = await _lock.resetPath();
    if (mounted) setState(() => _resetPath = path);
  }

  Future<void> _useBiometrics() async {
    if (_prompting) return;
    _prompting = true;
    final result = await _lock.unlockWithBiometrics();
    _prompting = false;
    _show(result);
  }

  Future<void> _retryLoading() async {
    setState(() => _checking = true);
    await _lock.load();
    if (!mounted) return;
    setState(() => _checking = false);
    if (_lock.isLocked) {
      await _findResetPath();
    } else {
      widget.onUnlocked?.call();
    }
  }

  void _type(String digit) {
    if (_checking || _pin.length == _length) return;
    if (_lock.retryAfter > Duration.zero) return;
    setState(() {
      _pin += digit;
      _message = '';
    });
    if (_pin.length == _length) _checkPin();
  }

  void _delete() {
    if (_checking || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _checkPin() async {
    setState(() => _checking = true);
    final result = await _lock.unlockWithPin(_pin);
    if (mounted) {
      setState(() {
        _checking = false;
        _pin = '';
      });
    }
    _show(result);
  }

  void _show(LockResult result) {
    if (!mounted) return;
    if (result.ok) {
      widget.onUnlocked?.call();
      return;
    }
    final message = switch (result.failure) {
      // Nothing went wrong, or it is on screen already.
      LockFailure.cancelled || LockFailure.pinUnreadable => '',
      _ => result.message,
    };
    setState(() => _message = message);
    if (_lock.problem != null) _findResetPath();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        _lock.problem != null ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    // The character, since some keyboards need Shift for digits.
    final digit = _numberPad[event.logicalKey] ?? event.character;
    if (digit == null || !_digit.hasMatch(digit)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _type(digit);
    return KeyEventResult.handled;
  }

  static final _digit = RegExp(r'^[0-9]$');

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _keys.requestFocus(),
    child: Focus(
      focusNode: _keys,
      autofocus: true,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: LockWait(
        builder: (context, wait) => Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: _lock.problem == null
              ? _pinParts(context, wait)
              : _problemParts(context, _lock.problem!),
        ),
      ),
    ),
  );

  Widget get _biometricButton => Btn(
    'Unlock with fingerprint or face',
    primary: true,
    onPressed: _useBiometrics,
  );

  List<Widget> _pinParts(BuildContext context, Duration wait) {
    final tokens = BorrdTheme.of(context);
    final note = body(context, size: 13.6, color: tokens.mute);
    final waiting = wait > Duration.zero;
    return [
      if (_biometrics) _biometricButton,
      Text(_biometrics ? 'or enter your PIN' : 'Enter your PIN', style: note),
      Semantics(
        container: true,
        // Tells how far the user is without reading digits aloud.
        liveRegion: true,
        label: _checking
            ? 'Checking the PIN'
            : '${_pin.length} of $_length digits',
        child: _Dots(filled: _pin.length, count: _length),
      ),
      if (waiting || _message.isNotEmpty)
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            waiting ? 'Too many wrong PINs.' : _message,
            textAlign: TextAlign.center,
          ),
        ),
      if (waiting)
        Text('Try again in ${waitText(wait)}', textAlign: TextAlign.center),
      _Pad(
        onDigit: waiting || _checking ? null : _type,
        onDelete: _pin.isEmpty || _checking ? null : _delete,
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: Text(
          relockText(_lock.relockDelay),
          style: note,
          textAlign: TextAlign.center,
        ),
      ),
    ];
  }

  List<Widget> _problemParts(BuildContext context, String problem) => [
    ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Text(problem, textAlign: TextAlign.center),
      ),
    ),
    if (_biometrics) _biometricButton,
    Btn('Try again', onPressed: _checking ? null : _retryLoading),
    if (_resetPath case final path? when !_biometrics)
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        // The path is long, so it can be copied.
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              const Text(
                'If this does not go away, the PIN is lost. You can remove the '
                'lock by hand. Your data stays as it is.',
              ),
              for (final (i, step) in [
                'Close borrd.',
                if (_lock.isDamaged)
                  'Open the app that manages your keyring, such as Passwords '
                      'and Keys or KWalletManager, and delete the entry '
                      '“$_keyringEntry”.',
                'Delete this file: $path',
                'Open borrd again, and set a new PIN in Settings.',
              ].indexed)
                Text('${i + 1}. $step'),
            ],
          ),
        ),
      ),
  ];
}

/// What the PIN's entry in the keyring is called on Linux, the only system where
/// a reset by hand is possible. It holds nothing else.
const _keyringEntry = 'io.github.danielwu05.borrd/FlutterSecureStorage';

/// When borrd locks again on this device.
String relockText(RelockDelay delay) => switch (delay) {
  RelockDelay.none when hasWindows =>
    'Locks again as soon as borrd is hidden, or after 1 minute without the '
        'window focus.',
  RelockDelay.oneMinute when hasWindows =>
    'Locks again after 1 minute without the window focus, also while borrd is '
        'still in view.',
  RelockDelay.fiveMinutes when hasWindows =>
    'Locks again after 5 minutes without the window focus, also while borrd is '
        'still in view.',
  RelockDelay.none => 'Locks again as soon as borrd goes to the background.',
  RelockDelay.oneMinute => 'Locks again after 1 minute in the background.',
  RelockDelay.fiveMinutes => 'Locks again after 5 minutes in the background.',
};

final _numberPad = {
  LogicalKeyboardKey.numpad0: '0',
  LogicalKeyboardKey.numpad1: '1',
  LogicalKeyboardKey.numpad2: '2',
  LogicalKeyboardKey.numpad3: '3',
  LogicalKeyboardKey.numpad4: '4',
  LogicalKeyboardKey.numpad5: '5',
  LogicalKeyboardKey.numpad6: '6',
  LogicalKeyboardKey.numpad7: '7',
  LogicalKeyboardKey.numpad8: '8',
  LogicalKeyboardKey.numpad9: '9',
};

class _Dots extends StatelessWidget {
  const _Dots({required this.filled, required this.count});

  final int filled, count;

  @override
  Widget build(BuildContext context) {
    final ink = BorrdTheme.of(context).ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        for (var i = 0; i < count; i++)
          Framed(
            color: i < filled ? ink : null,
            borderColor: ink,
            borderWidth: 2,
            radius: 7,
            child: const SizedBox.square(dimension: 10),
          ),
      ],
    );
  }
}

class _Pad extends StatelessWidget {
  const _Pad({required this.onDigit, required this.onDelete});

  /// Null while no digit can be typed.
  final ValueChanged<String>? onDigit;
  final VoidCallback? onDelete;

  static const _size = 60.0;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // The keys have a fixed size.
    maxScaleFactor: 1.8,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        for (final row in const ['123', '456', '789'])
          _row([for (final digit in row.split('')) _digit(digit)]),
        _row([
          const SizedBox.square(dimension: _size),
          _digit('0'),
          _Key(
            label: 'Delete',
            onTap: onDelete,
            child: (style) =>
                Icon(Icons.backspace_outlined, size: 24, color: style.color),
          ),
        ]),
      ],
    ),
  );

  Widget _row(List<Widget> keys) =>
      Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: keys);

  Widget _digit(String digit) => _Key(
    label: digit,
    onTap: onDigit == null ? null : () => onDigit!(digit),
    child: (style) => Text(digit, style: style),
  );
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap, required this.child});

  final String label;
  final VoidCallback? onTap;
  final Widget Function(TextStyle style) child;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: onTap,
      label: label,
      minSize: _Pad._size,
      radius: _Pad._size / 2,
      builder: (context, active) => Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Framed(
          color: active ? tokens.fill2 : tokens.fill,
          borderColor: active ? tokens.ink : tokens.line,
          borderWidth: 1.5,
          radius: _Pad._size / 2,
          child: SizedBox.square(
            dimension: _Pad._size - 3,
            child: Center(
              child: child(
                display(context, size: 20.8, weight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds again whenever the lock changes, and each second while another PIN
/// has to wait. `wait` is zero when one can be tried.
class LockWait extends ConsumerStatefulWidget {
  const LockWait({super.key, required this.builder});

  final Widget Function(BuildContext context, Duration wait) builder;

  @override
  ConsumerState<LockWait> createState() => _LockWaitState();
}

class _LockWaitState extends ConsumerState<LockWait> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(lockProvider);
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) {
        final wait = lock.retryAfter;
        _timer?.cancel();
        if (wait > Duration.zero) {
          // Just after the shown second has passed.
          _timer = Timer(
            Duration(milliseconds: wait.inMilliseconds % 1000 + 1),
            () => setState(() {}),
          );
        }
        return widget.builder(context, wait);
      },
    );
  }
}

/// `0:29`, `14:59` or `1:00:00`. A part of a second counts as a whole one.
String waitText(Duration wait) {
  final seconds = (wait.inMilliseconds / 1000).ceil();
  String two(int n) => '$n'.padLeft(2, '0');
  final minutes = seconds ~/ 60;
  final rest = two(seconds % 60);
  return minutes < 60
      ? '$minutes:$rest'
      : '${minutes ~/ 60}:${two(minutes % 60)}:$rest';
}
