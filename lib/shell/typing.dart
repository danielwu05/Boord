import 'package:flutter/widgets.dart';

/// Whether a text field has focus, so that keys belong to its text.
bool isTyping() {
  final focused = FocusManager.instance.primaryFocus?.context;
  return focused != null &&
      (focused.widget is EditableText ||
          focused.findAncestorWidgetOfExactType<EditableText>() != null);
}
