import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import '../ui/ui.dart';

/// Shows a colour and lets the user mix any other.
class ColourButton extends StatelessWidget {
  const ColourButton({
    super.key,
    required this.colour,
    required this.what,
    required this.onPicked,
  });

  final Color colour;

  /// Whose colour it is, such as `the tag Exam`.
  final String what;
  final ValueChanged<Color> onPicked;

  Future<void> _pick(BuildContext context) async {
    final picked = await showBorrdDialog<Color>(
      context,
      title: 'Colour of $what',
      builder: (_) => _Mix(colour),
    );
    if (picked != null && picked != colour && context.mounted) {
      onPicked(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: () => _pick(context),
      label: 'Colour of $what: ${hexOf(colour)}',
      minSize: 44,
      radius: tokens.r2,
      builder: (context, active) => Framed(
        borderColor: active ? tokens.ink : tokens.line,
        borderWidth: max(1, tokens.borderWidth),
        radius: tokens.r2,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Dot(color: colour, size: 22),
        ),
      ),
    );
  }
}

/// Closes with the mixed colour once the user wants it.
class _Mix extends StatefulWidget {
  const _Mix(this.colour);

  final Color colour;

  @override
  State<_Mix> createState() => _MixState();
}

class _MixState extends State<_Mix> {
  late Color _colour = widget.colour;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      ColourMixer(
        colour: _colour,
        onChanged: (colour) => setState(() => _colour = colour),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn(
            'Use this colour',
            primary: true,
            onPressed: () => Navigator.pop(context, _colour),
          ),
          Btn('Cancel', onPressed: () => Navigator.pop(context)),
        ],
      ),
    ],
  );
}
