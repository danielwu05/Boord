import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'pressable.dart';
import 'screen_size.dart';

/// A key number with a caption. When [value] is shortened, such as `12.8k`,
/// [exact] is the full text, shown on tap.
class BigNumber extends StatefulWidget {
  const BigNumber({
    super.key,
    required this.value,
    required this.label,
    this.accent = false,
    this.exact,
  });

  final String value, label;
  final bool accent;
  final String? exact;

  @override
  State<BigNumber> createState() => _BigNumberState();
}

class _BigNumberState extends State<BigNumber> {
  bool _showExact = false;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final exact = widget.exact ?? widget.value;
    final shortened = exact != widget.value;
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    return Pressable(
      onTap: shortened ? () => setState(() => _showExact = !_showExact) : null,
      button: shortened,
      label: '$exact ${widget.label}',
      minSize: shortened ? 36 : 0,
      radius: tokens.r1,
      builder: (_, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _showExact ? exact : widget.value,
              maxLines: 1,
              style: display(
                context,
                size: phone ? 28.8 : 36.8,
                weight: FontWeight.w700,
                color: widget.accent ? tokens.accent : tokens.ink,
              ).copyWith(height: 1.1),
            ),
          ),
          Text(
            widget.label,
            style: body(context, size: 12.8, color: tokens.mute),
          ),
        ],
      ),
    );
  }
}
