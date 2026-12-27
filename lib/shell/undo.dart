import 'dart:async';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/borrd_theme.dart';
import '../ui/ui.dart' hide TextInput;
import 'nav.dart';
import 'registry.dart';
import 'typing.dart';

/// Says [text] in a bar that floats over the page, with a button that calls
/// [onUndo]. It replaces the bar that is there, and goes away by itself or when
/// another page opens. What [onUndo] throws is shown in the bar.
void showUndo(BuildContext context, String text, VoidCallback onUndo) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(_undoProvider.notifier).offer(text, onUndo);

/// Closes the bar of [showUndo], for good. For a step within a page that needs
/// the space, such as a review. Not while widgets are being built.
void hideUndo(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(_undoProvider.notifier).hide();

final _undoProvider = NotifierProvider<_Undo, _Offer?>(_Undo.new);

class _Offer {
  _Offer(this.text, this.onUndo) : key = UniqueKey(), error = null;

  _Offer.failed(_Offer offer, Object this.error)
    : text = offer.text,
      onUndo = offer.onUndo,
      key = offer.key;

  final String text;
  final VoidCallback onUndo;

  /// The same after a failure, so that the bar keeps the focus.
  final Key key;
  final Object? error;
}

class _Undo extends Notifier<_Offer?> {
  /// Starts again with nothing on each visit, and when a hidden page is
  /// replaced, so that an old Undo cannot overwrite newer data. Also when the
  /// diary is locked: its page keeps its id, and the text may quote it.
  @override
  _Offer? build() {
    ref.watch(navProvider);
    ref.watch(currentPageProvider.select((page) => page.id));
    ref.watch(privateHiddenProvider);
    return null;
  }

  void offer(String text, VoidCallback onUndo) => state = _Offer(text, onUndo);

  void hide() => state = null;

  void close(_Offer offer) {
    if (identical(state, offer)) state = null;
  }

  void undo(_Offer offer) {
    if (!identical(state, offer)) return;
    // Before the call, which may offer something itself.
    state = null;
    try {
      offer.onUndo();
    } catch (error) {
      state ??= _Offer.failed(offer, error);
    }
  }
}

/// Where the bar of [showUndo] appears, over a page that fills the same space.
class UndoHost extends ConsumerWidget {
  const UndoHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(_undoProvider);
    if (offer == null) return const SizedBox.shrink();
    final insets = MediaQuery.paddingOf(context);
    final capture = ScreenSize.of(context).isNarrow ? 44 : 48;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        10 + insets.left,
        10 + insets.top,
        10 + insets.right,
        // Above the button for quick capture.
        14 + capture + 10 + insets.bottom,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: _Bar(key: offer.key, offer: offer),
      ),
    );
  }
}

class _Bar extends ConsumerStatefulWidget {
  const _Bar({super.key, required this.offer});

  final _Offer offer;

  @override
  ConsumerState<_Bar> createState() => _BarState();
}

class _BarState extends ConsumerState<_Bar> {
  static const _time = Duration(seconds: 10);

  Timer? _timer;
  bool _hovered = false, _focused = false;

  /// Whether the user can reach the bar: no dialog or lock is above it.
  bool _reachable = true;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reachable =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    _restart();
  }

  @override
  void didUpdateWidget(_Bar old) {
    super.didUpdateWidget(old);
    if (!identical(old.offer, widget.offer)) _restart();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _timer?.cancel();
    super.dispose();
  }

  /// Gives the bar its full time, or no end while the user may be using it.
  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (_hovered ||
        _focused ||
        !_reachable ||
        MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    _timer = Timer(_time, _close);
  }

  void _close() => ref.read(_undoProvider.notifier).close(widget.offer);

  void _undo() => ref.read(_undoProvider.notifier).undo(widget.offer);

  bool _onKey(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyZ ||
        !(keys.isControlPressed || keys.isMetaPressed) ||
        keys.isAltPressed ||
        keys.isShiftPressed ||
        !_reachable ||
        isTyping()) {
      return false;
    }
    _undo();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final error = widget.offer.error;
    final message = SingleChildScrollView(
      primary: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(widget.offer.text),
          ),
          if (error != null)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                'This could not be undone. $error',
                style: body(context, weight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Btn('Undo', small: true, onPressed: _undo),
        IconBtn(
          Icons.close,
          small: true,
          label: 'Close the message',
          onPressed: _close,
        ),
      ],
    );
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _restart();
      },
      onExit: (_) {
        _hovered = false;
        _restart();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          _focused = focused;
          _restart();
        },
        child: ConstrainedBox(
          key: const Key('undo'),
          constraints: const BoxConstraints(maxWidth: 560),
          child: Framed(
            color: tokens.card,
            borderColor: tokens.ink,
            borderWidth: 1.5,
            radius: tokens.r2,
            shadow: const [
              BoxShadow(
                color: Color(0x260b1f4b),
                offset: Offset(0, 2),
                blurRadius: 10,
              ),
            ],
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: LayoutBuilder(
              builder: (context, box) =>
                  box.maxWidth < MediaQuery.textScalerOf(context).scale(270)
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          child: SizedBox(
                            width: double.infinity,
                            child: message,
                          ),
                        ),
                        buttons,
                      ],
                    )
                  : Row(
                      spacing: 8,
                      children: [
                        Expanded(child: message),
                        buttons,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
