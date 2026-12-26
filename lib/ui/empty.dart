import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'framed.dart';
import 'numbers.dart';

/// What a list says while it has nothing to show.
class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      text,
      style: body(context, size: 14.4, color: BorrdTheme.of(context).mute),
    ),
  );
}

/// How many items a shortened list leaves out. Shows nothing for zero.
class MoreLine extends StatelessWidget {
  const MoreLine(this.hidden, {super.key});

  final int hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden <= 0) return const SizedBox.shrink();
    final tokens = BorrdTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          DashedLine(color: tokens.line),
          Text(
            '+ ${full(hidden)} more',
            style: body(context, size: 13.6, color: tokens.mute),
          ),
        ],
      ),
    );
  }
}
