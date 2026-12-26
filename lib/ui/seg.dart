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
  });

  final List<(T, String)> options;
  final T value;

  /// Null disables the control.
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => _Segments(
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
  });

  final List<(T, String)> options;
  final Set<T> values;

  /// Gets the new set. Null disables the control.
  final ValueChanged<Set<T>>? onChanged;

  @override
  Widget build(BuildContext context) => _Segments(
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
  const _Segments({required this.options});

  final List<({String text, bool on, VoidCallback? onTap})> options;

  @override
  Widget build(BuildContext context) {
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Center(
                widthFactor: 1,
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
