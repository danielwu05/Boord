import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;

import '../theme/borrd_theme.dart';
import 'dialog.dart';
import 'field.dart';
import 'framed.dart';
import 'pressable.dart';

final _lineBreaks = RegExp(r'[\n\r\v\f\u0085\u2028\u2029]+');
final _lineBreakAtEnd = RegExp(r'[\n\r\v\f\u0085\u2028\u2029]$');

/// How a line of text is drawn in the inputs: like any other text, without what
/// Material adds to text fields.
TextStyle _lineStyle(BuildContext context, {Color? color}) =>
    DefaultTextStyle.of(context).style
        .merge(body(context, color: color))
        .copyWith(
          inherit: false,
          letterSpacing: 0,
          textBaseline: TextBaseline.alphabetic,
        );

double _lineHeight(BuildContext context) {
  final painter = TextPainter(
    text: TextSpan(text: ' ', style: _lineStyle(context)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  final height = painter.preferredLineHeight;
  painter.dispose();
  return height;
}

/// The space above and below the one line of a [TextInput], border included. It
/// is what puts the text in the middle, at the height of the other inputs.
double _lineSpace(BuildContext context) {
  final line = _lineHeight(context);
  final border = max(1.0, BorrdTheme.of(context).borderWidth);
  return max(8 + border, (44 - line) / 2);
}

/// Puts a button beside an input of one line at the same height as the input,
/// where the two are lined up by their ends.
class BesideInput extends StatelessWidget {
  const BesideInput({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = _lineHeight(context);
    return SizedBox(
      height: line + 2 * _lineSpace(context),
      child: Center(widthFactor: 1, child: child),
    );
  }
}

/// A text box. Use [controller] or [initialValue], not both. With [maxLines]
/// above 1 it starts at that height and grows with its text. With one line,
/// line breaks in pasted text become spaces.
///
/// [initialValue] is read once. Where the same place shows one record after
/// another, give it a key such as `ValueKey(record.id)`. Without it, the text
/// of the previous record stays, and is then saved to the wrong one.
class TextInput extends StatefulWidget {
  const TextInput({
    super.key,
    this.controller,
    this.initialValue,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.keyboardType,
    this.maxLines = 1,
    this.obscure = false,
    this.autofocus = false,
  }) : assert(controller == null || initialValue == null);

  final TextEditingController? controller;
  final String? initialValue, hint;
  final ValueChanged<String>? onChanged, onSubmitted;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool obscure, autofocus;

  @override
  State<TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<TextInput> {
  late final _ownController = TextEditingController(text: widget.initialValue);
  late final _ownFocus = FocusNode();

  @override
  void dispose() {
    _ownController.dispose();
    _ownFocus.dispose();
    super.dispose();
  }

  /// Pastes into a single line. Flutter would remove line breaks without a
  /// trace, before any formatter could turn them into spaces.
  Future<void> _paste(
    EditableTextState? field,
    SelectionChangedCause cause,
  ) async {
    final pasted = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (pasted == null || field == null || !field.mounted) return;
    final value = field.textEditingValue;
    final selection = value.selection;
    if (!selection.isValid) return;
    var text = pasted.replaceAll(_lineBreaks, ' ');
    // A break at the edge of the field separates nothing.
    if (selection.start == 0 && pasted.startsWith(_lineBreaks)) {
      text = text.substring(1);
    }
    if (text.isNotEmpty &&
        selection.end == value.text.length &&
        _lineBreakAtEnd.hasMatch(pasted)) {
      text = text.substring(0, text.length - 1);
    }
    field.userUpdateTextEditingValue(
      TextEditingValue(
        text: value.text.replaceRange(selection.start, selection.end, text),
        selection: TextSelection.collapsed(
          offset: selection.start + text.length,
        ),
      ),
      cause,
    );
    if (cause == SelectionChangedCause.toolbar) field.hideToolbar();
  }

  /// What a [TextField] uses by itself.
  static final _defaultMenu = const TextField().contextMenuBuilder;

  Widget _menu(BuildContext context, EditableTextState field) =>
      AdaptiveTextSelectionToolbar.buttonItems(
        anchors: field.contextMenuAnchors,
        buttonItems: [
          for (final item in field.contextMenuButtonItems)
            item.type == ContextMenuButtonType.paste
                ? item.copyWith(
                    onPressed: () =>
                        _paste(field, SelectionChangedCause.toolbar),
                  )
                : item,
        ],
      );

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final focus = widget.focusNode ?? _ownFocus;
    final oneLine = widget.maxLines == 1;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderSide: BorderSide(color: color, width: max(1, tokens.borderWidth)),
      borderRadius: BorderRadius.circular(tokens.r2),
      gapPadding: 0,
    );
    // Text fields add Material's letter spacing unless told otherwise.
    TextStyle text(Color color) => oneLine
        ? _lineStyle(context, color: color)
        : body(context, color: color).copyWith(letterSpacing: 0);
    return ListenableBuilder(
      listenable: focus,
      builder: (context, child) =>
          FocusRing(visible: focus.hasFocus, radius: tokens.r2, child: child!),
      child: FieldCaption(
        builder: (context, caption) => Semantics(
          label: caption,
          child: Material(
            type: MaterialType.transparency,
            child: Actions(
              actions: {
                if (oneLine)
                  PasteTextIntent: CallbackAction<PasteTextIntent>(
                    onInvoke: (intent) => _paste(
                      focus.context
                          ?.findAncestorStateOfType<EditableTextState>(),
                      intent.cause,
                    ),
                  ),
              },
              child: TextField(
                controller: widget.controller ?? _ownController,
                focusNode: focus,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                keyboardType: widget.keyboardType,
                minLines: widget.maxLines,
                maxLines: oneLine ? 1 : null,
                obscureText: widget.obscure,
                autofocus: widget.autofocus,
                contextMenuBuilder: oneLine ? _menu : _defaultMenu,
                style: text(tokens.ink),
                cursorColor: tokens.accent,
                decoration: InputDecoration(
                  isDense: true,
                  // Computers get a tighter one, which moves the text up.
                  visualDensity: VisualDensity.standard,
                  filled: true,
                  fillColor: tokens.fill,
                  hoverColor: Colors.transparent,
                  hintText: widget.hint,
                  hintStyle: text(tokens.mute),
                  hintMaxLines: 10,
                  constraints: const BoxConstraints(minHeight: 44),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12 + max(1, tokens.borderWidth),
                    vertical: oneLine ? _lineSpace(context) : 10,
                  ),
                  enabledBorder: border(tokens.line),
                  focusedBorder: border(tokens.ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice of one out of a longer list, which opens in a dialog titled with
/// the surrounding [Field]'s label.
class SelectInput<T> extends StatefulWidget {
  const SelectInput({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.hint = 'Choose',
  });

  final List<(T, String)> options;

  /// A value that is not an option shows [hint].
  final T? value;

  /// Null disables the input.
  final ValueChanged<T>? onChanged;

  final String hint;

  @override
  State<SelectInput<T>> createState() => _SelectInputState<T>();
}

class _SelectInputState<T> extends State<SelectInput<T>> {
  Future<void> _pick(String title) async {
    // Wrapped in a record, so that a null option differs from closing.
    final picked = await showBorrdDialog<(T,)>(
      context,
      title: title,
      builder: (context) =>
          _Options<T>(options: widget.options, value: widget.value),
    );
    if (picked != null && mounted) widget.onChanged?.call(picked.$1);
  }

  @override
  Widget build(BuildContext context) => FieldCaption(builder: _build);

  Widget _build(BuildContext context, String? caption) {
    final SelectInput(:options, :value, :onChanged, :hint) = widget;
    final tokens = BorrdTheme.of(context);
    String? current;
    for (final (option, text) in options) {
      if (option == value) current = text;
    }
    return Pressable(
      onTap: onChanged == null ? null : () => _pick(caption ?? hint),
      label: [?caption, current ?? hint].join(', '),
      minSize: 44,
      radius: tokens.r2,
      builder: (context, active) => Opacity(
        opacity: onChanged == null ? 0.4 : 1,
        child: Framed(
          color: active ? tokens.fill2 : tokens.fill,
          borderColor: tokens.line,
          borderWidth: max(1, tokens.borderWidth),
          radius: tokens.r2,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: _IconAtEnd(
            text: current ?? hint,
            style: body(
              context,
              color: current == null ? tokens.mute : tokens.ink,
            ),
            icon: Icons.expand_more,
            iconColor: tokens.mute,
          ),
        ),
      ),
    );
  }
}

class _Options<T> extends StatelessWidget {
  const _Options({required this.options, required this.value});

  final List<(T, String)> options;
  final T? value;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (option, text) in options)
          Pressable(
            onTap: () => Navigator.pop(context, (option,)),
            selected: option == value,
            autofocus: option == value,
            minSize: 44,
            radius: tokens.r2,
            builder: (context, active) => Framed(
              color: active ? tokens.fill2 : null,
              radius: tokens.r2,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: _IconAtEnd(
                text: text,
                style: body(
                  context,
                  weight: option == value ? FontWeight.w700 : FontWeight.w400,
                ),
                icon: option == value ? Icons.check : null,
                iconColor: tokens.accent,
              ),
            ),
          ),
      ],
    );
  }
}

class _IconAtEnd extends StatelessWidget {
  const _IconAtEnd({
    required this.text,
    required this.style,
    required this.icon,
    required this.iconColor,
  });

  final String text;
  final TextStyle style;
  final IconData? icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(child: Text(text, style: style)),
      if (icon != null)
        Icon(icon, size: 18, color: iconColor, applyTextScaling: true),
    ],
  );
}
