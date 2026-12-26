import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';

/// A form field: a caption above an input. The inputs in `ui.dart` read the
/// caption to screen readers as their own.
class Field extends StatelessWidget {
  const Field({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  /// The caption of the field around [context].
  static String? labelOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FieldLabel>()?.label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(label, style: body(context, size: 14.4)),
        _FieldLabel(label: label, child: child),
      ],
    ),
  );
}

class _FieldLabel extends InheritedWidget {
  const _FieldLabel({required this.label, required super.child});

  final String label;

  @override
  bool updateShouldNotify(_FieldLabel old) => label != old.label;
}
