import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/app_switcher.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'lock_controller.dart';
import 'lock_panel.dart';
import 'lock_providers.dart';
import 'module.dart';
import 'nav.dart';
import 'page_top.dart';
import 'registry.dart';

export 'lock_providers.dart';

/// Keeps [child], the whole app with its dialogs, out of sight and out of reach
/// while the app is locked, and until it is known whether it is.
///
/// What is below stays alive, so unsaved text is still there afterwards.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> {
  late final LockController _lock;
  late final AppLifecycleListener _lifecycle;
  late bool _covered;

  /// Whether the system may be showing a picture of the app.
  bool _away = false;

  /// Everything below the lock.
  final _below = FocusScopeNode(debugLabel: 'Below the lock');

  /// Gives back the focus and the cursor that the cover took away.
  VoidCallback? _restore;

  /// Runs while another window has the focus.
  Timer? _focusTimer;

  @override
  void initState() {
    super.initState();
    _lock = ref.read(lockProvider)..addListener(_onLock);
    _covered = _lock.locksApp;
    _away = _isAway(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(
      onHide: _lock.didEnterBackground,
      // Before the first frame, so the content does not flash.
      onShow: _lock.didReturn,
      onStateChange: _onState,
    );
    if (WidgetsBinding.instance.lifecycleState case final state?) {
      _followFocus(state);
    }
    _lock.load();
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _lifecycle.dispose();
    _lock.removeListener(_onLock);
    _below.dispose();
    super.dispose();
  }

  static bool _isAway(AppLifecycleState? state) => switch (state) {
    null || AppLifecycleState.resumed => false,
    AppLifecycleState.inactive => isPicturedWhenInactive,
    _ => true,
  };

  void _followFocus(AppLifecycleState state) {
    if (!hasWindows) return;
    if (state == AppLifecycleState.resumed) {
      _focusTimer?.cancel();
      _focusTimer = null;
      _lock.didGainFocus();
    } else {
      _lock.didLoseFocus();
      if (_focusTimer == null) _checkFocusLater();
    }
  }

  /// Looks again at least every ten seconds, since timers stand still while the
  /// device sleeps.
  void _checkFocusLater() {
    const longest = Duration(seconds: 10);
    final left = _lock.focusTimeLeft ?? longest;
    _focusTimer = Timer(left < longest ? left : longest, () {
      _lock.checkFocus();
      _checkFocusLater();
    });
  }

  void _onState(AppLifecycleState state) {
    _followFocus(state);
    final away = _isAway(state);
    if (away == _away) return;
    setState(() => _away = away);
    // Hidden apps draw nothing by themselves.
    if (away && _lock.hasPin) SchedulerBinding.instance.scheduleForcedFrame();
  }

  void _onLock() {
    if (!mounted) return;
    if (_lock.loaded) {
      // When the whole app is covered, the diary stays open below, with its
      // unsaved text.
      ref
          .read(privateHiddenProvider.notifier)
          .set(_lock.isLocked && _lock.scope == LockScope.diary);
    }
    final covered = _lock.locksApp;
    if (covered && !_covered) {
      // The last one is still waiting when an unlock lasted for no frame.
      _restore ??= _rememberFocus();
    } else if (!covered && _covered) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _covered) return;
        final restore = _restore;
        _restore = null;
        // After a start nothing had the focus yet, and without it Tab would do
        // nothing.
        restore == null ? _below.requestFocus() : restore();
      });
    }
    setState(() => _covered = covered);
  }

  VoidCallback _rememberFocus() {
    // Not the primary focus: computers take that away before the app is
    // hidden, but the scopes still know what had it.
    FocusNode focus = _below;
    while (focus is FocusScopeNode) {
      final child = focus.focusedChild;
      if (child == null) break;
      focus = child;
    }
    TextEditingController? textOf(FocusNode node) => node.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.widget
        .controller;
    final before = textOf(focus)?.value;
    return () {
      if (!(focus.context?.mounted ?? false)) return _below.requestFocus();
      focus.requestFocus();
      // On computers a field selects all its text when it gets the focus, and
      // the next key would replace it.
      FocusManager.instance.applyFocusChangesIfNeeded();
      final text = textOf(focus);
      if (text != null && before != null && text.text == before.text) {
        text.selection = before.selection;
      }
    };
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(
        offstage: _covered,
        child: TickerMode(
          // Also turns off the shell's keyboard shortcuts.
          enabled: !_covered,
          child: ExcludeFocus(
            excluding: _covered,
            child: FocusScope(node: _below, child: widget.child),
          ),
        ),
      ),
      if (_covered) _lock.loaded ? const _LockScreen() : const _Waiting(),
      if (_away && _lock.hasPin) const _Cover(),
    ],
  );
}

/// Has to be above the [MaterialApp], since what is asked first about the back
/// button is what was built first.
class LockBackButton extends ConsumerStatefulWidget {
  const LockBackButton({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockBackButton> createState() => _LockBackButtonState();
}

class _LockBackButtonState extends ConsumerState<LockBackButton>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Leaves the app instead of changing what is below the lock.
  @override
  Future<bool> didPopRoute() async {
    if (!ref.read(lockProvider).locksApp) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _LockScreen extends StatelessWidget {
  const _LockScreen();

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: true,
    namesRoute: true,
    explicitChildNodes: true,
    label: 'App locked',
    child: FocusScope(
      autofocus: true,
      // Selecting the reset path needs an overlay, and the app's is below.
      child: Overlay.wrap(
        child: ColoredBox(
          color: BorrdTheme.of(context).card,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    const _Logo(),
                    const _Title('borrd is locked'),
                    const LockPanel(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) =>
      const ExcludeSemantics(child: BorrdLogo(size: Size(48, 70)));
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: display(context, size: 22.4, weight: FontWeight.w700),
      textAlign: TextAlign.center,
    ),
  );
}

/// Shown until the lock was read. That is normally a moment, but the system may
/// first ask for a password of its own.
class _Waiting extends StatefulWidget {
  const _Waiting();

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  late final Timer _timer;
  bool _isLong = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      const Duration(seconds: 2),
      () => setState(() => _isLong = true),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: BorrdTheme.of(context).background,
    child: _isLong
        ? const SafeArea(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Checking the app lock. If your device asks for a password '
                  'to open its secure storage, enter it there.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        : null,
  );
}

/// What the app switcher shows instead of the content.
class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: BorrdTheme.of(context).background,
    child: const Center(child: _Logo()),
  );
}

/// Like the original, but pages that are hidden by the lock stay in the
/// navigation and ask for the PIN when they are opened.
final lockedPages = pagesProvider.overrideWith((ref) {
  final hidden = ref.watch(privateHiddenProvider);
  return List.unmodifiable([
    for (final module in ref.watch(modulesProvider))
      for (final page in module.pages)
        hidden && page.private ? _locked(page) : page,
  ]);
});

PageDef _locked(PageDef page) => PageDef(
  id: page.id,
  title: page.title,
  icon: page.icon,
  group: page.group,
  inNavigation: page.inNavigation,
  private: true,
  builder: (_) => _LockedPage(page.title),
);

class _LockedPage extends StatelessWidget {
  const _LockedPage(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageTop(title: title),
      const SizedBox(height: 16),
      const Center(child: _Logo()),
      const SizedBox(height: 12),
      _Title('Your ${title.toLowerCase()} is locked'),
      const SizedBox(height: 12),
      const LockPanel(),
      const SizedBox(height: 12),
      Center(
        child: Btn(
          'Back to Today',
          small: true,
          onPressed: () => goTo(context, todayPage),
        ),
      ),
    ],
  );
}
