import 'package:borrd/shell/app_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

void main() {
  test('ending one message shows what another one still has to say', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final message = container.read(appMessageProvider.notifier);
    String? shown() => container.read(appMessageProvider);
    message
      ..show('a', 'A')
      ..show('b', 'B');
    expect(shown(), 'B');
    message.clear('b');
    expect(shown(), 'A');
    message.clear('b');
    expect(shown(), 'A');
    message.close();
    expect(shown(), isNull);
  });

  testWidgets('fits, also when it is long', (tester) async {
    await expectNoOverflowEverywhere(
      tester,
      (_) => const _Said(child: AppMessageHost(child: SizedBox.expand())),
    );
    expect(find.textContaining('could not be saved'), findsOneWidget);
  });
}

class _Said extends ConsumerStatefulWidget {
  const _Said({required this.child});

  final Widget child;

  @override
  ConsumerState<_Said> createState() => _SaidState();
}

class _SaidState extends ConsumerState<_Said> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref
          .read(appMessageProvider.notifier)
          .show(this, 'Some diary text could not be saved. ' * 4),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
