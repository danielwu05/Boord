import 'package:flutter/widgets.dart';

import '../../ui/ui.dart';

/// A labelled choice of one out of a few values. A stored value that is not
/// among them selects none.
class SettingSeg<T> extends StatelessWidget {
  const SettingSeg({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Field(
    label: label,
    child: Seg<T>(options: options, value: value, onChanged: onChanged),
  );
}
