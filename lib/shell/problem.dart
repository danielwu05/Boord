import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';

/// Says why something could not be done, also to screen readers.
class Problem extends StatelessWidget {
  const Problem(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      liveRegion: true,
      child: Text(text, style: body(context, weight: FontWeight.w700)),
    ),
  );
}
