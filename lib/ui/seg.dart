import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'framed.dart';
import 'pressable.dart';

/// A choice of one out of a few options, each a value and its text.
///
/// In a `PageHeader` the options are joined into one control.
class Seg<T> extends StatelessWidget {
  const Seg({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.even = false,
  });

  final List<(T, String)> options;
  final T value;

  /// Gives all options the same width and fills the line with them, where that
  /// has room for every text. For a set that belongs on one line, like a week.
  final bool even;

  /// Null disables the control.
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => _Segments(
    even: even,
    options: [
      for (final (option, text) in options)
        (
          text: text,
          on: option == value,
          onTap: onChanged == null ? null : () => onChanged!(option),
        ),
    ],
  );
}

/// A choice of any number of options.
class MultiSeg<T> extends StatelessWidget {
  const MultiSeg({
    super.key,
    required this.options,
    required this.values,
    required this.onChanged,
    this.even = false,
  });

  /// As in [Seg.even].
  final bool even;

  final List<(T, String)> options;
  final Set<T> values;

  /// Gets the new set. Null disables the control.
  final ValueChanged<Set<T>>? onChanged;

  @override
  Widget build(BuildContext context) => _Segments(
    even: even,
    options: [
      for (final (option, text) in options)
        (
          text: text,
          on: values.contains(option),
          onTap: onChanged == null
              ? null
              : () => onChanged!(
                  values.contains(option)
                      ? values.difference({option})
                      : {...values, option},
                ),
        ),
    ],
  );
}

class _Segments extends StatelessWidget {
  const _Segments({required this.options, this.even = false});

  final bool even;

  final List<({String text, bool on, VoidCallback? onTap})> options;

  @override
  Widget build(BuildContext context) {
    if (!even) return _build(context, 12, null);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 6.0;
        final border = max(1.0, BorrdTheme.of(context).borderWidth);
        final cell =
            (box.maxWidth - gap * (options.length - 1)) / options.length;
        var widest = 0.0;
        for (final option in options) {
          final painter = TextPainter(
            text: TextSpan(text: option.text, style: body(context, size: 13.6)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          widest = max(widest, painter.width);
          painter.dispose();
        }
        final space = (cell - widest) / 2 - border;
        return space < 3 ? _build(context, 12, null) : _build(context, 3, gap);
      },
    );
  }

  /// With an [evenGap] the options share the line.
  Widget _build(BuildContext context, double side, double? evenGap) {
    final tokens = BorrdTheme.of(context);
    final width = max(1.0, tokens.borderWidth);
    final joined =
        context.dependOnInheritedWidgetOfExactType<JoinSegments>() != null;
    final segments = [
      for (final option in options)
        Pressable(
          onTap: option.onTap,
          selected: option.on,
          minSize: joined ? 44 - 2 * width : 44,
          radius: joined ? 0 : tokens.r2,
          ringInside: joined,
          builder: (context, active) => Opacity(
            opacity: option.onTap == null ? 0.4 : 1,
            child: Framed(
              color: option.on ? tokens.ink : (active ? tokens.fill2 : null),
              borderColor: joined
                  ? null
                  : (option.on ? tokens.ink : tokens.line),
              borderWidth: width,
              radius: joined ? 0 : tokens.r2,
              padding: EdgeInsets.symmetric(horizontal: side, vertical: 6),
              child: Center(
                widthFactor: evenGap == null ? 1 : null,
                heightFactor: 1,
                child: Text(
                  option.text,
                  textAlign: TextAlign.center,
                  style: body(
                    context,
                    size: 13.6,
                    color: option.on ? tokens.card : tokens.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    if (evenGap != null) {
      return Row(
        spacing: evenGap,
        children: [for (final segment in segments) Expanded(child: segment)],
      );
    }
    if (!joined) return Wrap(spacing: 6, runSpacing: 6, children: segments);
    return Framed(
      color: tokens.card,
      borderColor: tokens.line,
      borderWidth: width,
      radius: tokens.r2,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(max(0, tokens.r2 - width)),
        child: Wrap(children: segments),
      ),
    );
  }
}

/// Joins the options of every [Seg] below it into one control.
class JoinSegments extends InheritedWidget {
  const JoinSegments({super.key, required super.child});

  @override
  bool updateShouldNotify(JoinSegments old) => false;
}
