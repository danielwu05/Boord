import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/borrd_theme.dart';
import '../ui/ui.dart';

/// Something urgent that the user has to read wherever they are, such as why a
/// window did not close. It covers the page, dialogs and the lock, so it must
/// not quote anything private.
final appMessageProvider = NotifierProvider<AppMessage, String?>(
  AppMessage.new,
);

class AppMessage extends Notifier<String?> {
  final _texts = <Object, String>{};

  @override
  String? build() => null;

  /// Says [text] until the user closes it or [owner] calls [clear].
  void show(Object owner, String text) {
    _texts[owner] = text;
    state = text;
  }

  /// Whether the user has not closed what [owner] said.
  bool isShowing(Object owner) => _texts.containsKey(owner);

  /// Ends what [owner] said. What others said stays.
  void clear(Object owner) {
    if (_texts.remove(owner) != null) state = _texts.values.lastOrNull;
  }

  void close() {
    _texts.clear();
    state = null;
  }
}

/// Shows the [appMessageProvider] over [child], which is the whole app.
class AppMessageHost extends ConsumerWidget {
  const AppMessageHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(appMessageProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (text != null)
          SafeArea(
            minimum: const EdgeInsets.all(10),
            child: Align(
              alignment: Alignment.topCenter,
              child: _Message(
                text,
                onClose: ref.read(appMessageProvider.notifier).close,
              ),
            ),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Framed(
        color: tokens.card,
        borderColor: tokens.accent,
        borderWidth: 2,
        radius: tokens.r2,
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    text,
                    style: body(context, weight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            IconBtn(
              Icons.close,
              label: 'Close the message',
              small: true,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
