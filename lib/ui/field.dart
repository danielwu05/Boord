import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';

/// A form field: a caption above an input. The inputs in `ui.dart` take the
/// caption as their own name for screen readers. With anything else inside, the
/// caption is read as plain text.
class Field extends StatefulWidget {
  const Field({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  /// The caption of the field around [context]. An input that uses it as its
  /// name for screen readers should get it from [FieldCaption] instead, so
  /// that it is read only once.
  static String? labelOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FieldScope>()?.label;

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  /// The inputs that carry the caption, so that it is not read twice.
  int _named = 0;

  void _addNamed(int change) {
    _named += change;
    // Inputs come and go while the page is being built.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        ExcludeSemantics(
          excluding: _named > 0,
          child: Text(widget.label, style: body(context, size: 14.4)),
        ),
        _FieldScope(state: this, label: widget.label, child: widget.child),
      ],
    ),
  );
}

class _FieldScope extends InheritedWidget {
  const _FieldScope({
    required this.state,
    required this.label,
    required super.child,
  });

  final _FieldState state;
  final String label;

  @override
  bool updateShouldNotify(_FieldScope old) =>
      label != old.label || state != old.state;
}

/// Gives an input the caption of the [Field] around it, if there is one. The
/// input has to use it as its name for screen readers.
class FieldCaption extends StatefulWidget {
  const FieldCaption({super.key, required this.builder});

  final Widget Function(BuildContext context, String? caption) builder;

  @override
  State<FieldCaption> createState() => _FieldCaptionState();
}

class _FieldCaptionState extends State<FieldCaption> {
  _FieldState? _field;
  String? _caption;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.dependOnInheritedWidgetOfExactType<_FieldScope>();
    _caption = scope?.label;
    if (scope?.state == _field) return;
    _field?._addNamed(-1);
    _field = scope?.state;
    _field?._addNamed(1);
  }

  @override
  void dispose() {
    _field?._addNamed(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _caption);
}
