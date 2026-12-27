import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'when.dart';

/// The four grades, each with the time of the next review it leads to.
class GradeBar extends StatelessWidget {
  const GradeBar({
    super.key,
    required this.next,
    required this.now,
    required this.onGrade,
  });

  /// From `ReviewEngine.preview`.
  final Map<int, DateTime> next;
  final DateTime now;
  final ValueChanged<int> onGrade;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final em = MediaQuery.textScalerOf(context).scale(16);
    Widget button(int grade, String name) {
      final gap = gapText(next[grade]!, now);
      return Pressable(
        onTap: () => onGrade(grade),
        label: '$name, next review ${_spoken(gap)}',
        minSize: 60,
        radius: tokens.r2,
        builder: (context, active) => Framed(
          color: active ? tokens.fill2 : tokens.card,
          borderColor: tokens.ink,
          borderWidth: max(1, tokens.borderWidth),
          radius: tokens.r2,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Center(
            heightFactor: 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: display(context, weight: FontWeight.w500),
                ),
                Text(
                  gap,
                  textAlign: TextAlign.center,
                  style: body(context, size: 12.8, color: tokens.mute),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Two rows when four buttons would break their words.
        final columns = constraints.maxWidth < em * 19 ? 2 : 4;
        final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(key: grade, value: name) in gradeNames.entries)
              SizedBox(
                // Rounding must not push the last one to the next line.
                width: width - 0.01,
                child: button(grade, name),
              ),
          ],
        );
      },
    );
  }

  static String _spoken(String gap) => gap == 'tomorrow' ? gap : 'in $gap';
}

/// A wide main button, such as "Show answer".
class WideBtn extends StatelessWidget {
  const WideBtn(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 56),
    child: Btn(label, primary: true, onPressed: onPressed),
  );
}

/// How sure the user can be before seeing an answer, in percent.
const confidences = {
  25: 'Guessing',
  50: 'Unsure',
  75: 'Fairly sure',
  95: 'Sure',
};

/// Buttons that say how sure the user is, and show the answer too.
class ConfidenceBar extends StatelessWidget {
  const ConfidenceBar({super.key, required this.onPick});

  /// Gets a key of [confidences].
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Text(
        'Or say how sure you are, to compare with your results later.',
        style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final MapEntry(key: percent, value: name) in confidences.entries)
            Btn(name, small: true, onPressed: () => onPick(percent)),
        ],
      ),
    ],
  );
}

/// Says that something could not be saved, and why.
class Problem extends StatelessWidget {
  const Problem(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: Text(text, style: body(context, weight: FontWeight.w700)),
    ),
  );
}

/// Names the keys of a step. Phones have no room to spare, and rarely keys.
class KeyHint extends StatelessWidget {
  const KeyHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (ScreenSize.of(context) == ScreenSize.phone) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
      ),
    );
  }
}

/// Ignores taps just after a step. The buttons of the next step are in the
/// same place, so the second tap of a double tap would press one of them. The
/// same goes for a grade key that is pressed twice.
mixin StepGuard<T extends StatefulWidget> on State<T> {
  Timer? _timer;

  bool get settling => _timer?.isActive ?? false;

  /// Call when the review opens and after each step.
  void settle() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), () {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// The keys of a review: Space or Enter for [onReveal], the first letters of
/// [confidences] for [onConfidence], and 1 to 4 for [onGrade].
///
/// They do nothing while the user types, and a button that has the focus keeps
/// Space and Enter for itself.
class ReviewKeys extends StatefulWidget {
  const ReviewKeys({
    super.key,
    required this.step,
    this.onReveal,
    this.onConfidence,
    this.onGrade,
    this.field,
    required this.child,
  });

  /// Changes with each step, whose buttons then replace the focused one.
  final Object step;

  final VoidCallback? onReveal;
  final ValueChanged<int>? onConfidence;
  final ValueChanged<int>? onGrade;

  /// The text box of this step, which then gets the focus.
  final FocusNode? field;

  final Widget child;

  @override
  State<ReviewKeys> createState() => _ReviewKeysState();
}

class _ReviewKeysState extends State<ReviewKeys> {
  final _node = FocusNode(debugLabel: 'Review', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    _takeFocus();
  }

  @override
  void didUpdateWidget(ReviewKeys old) {
    super.didUpdateWidget(old);
    if (old.step != widget.step) _takeFocus();
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _takeFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    // A dialog above the page keeps its focus.
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      (widget.field ?? _node).requestFocus();
    }
  });

  static bool get _isTyping {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        _isTyping ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final grade = _grades[event.logicalKey] ?? _places[event.physicalKey];
    if (grade != null && widget.onGrade != null) {
      widget.onGrade!(grade);
      return KeyEventResult.handled;
    }
    final sure = _confidenceOf(event);
    if (sure != null && widget.onConfidence != null) {
      widget.onConfidence!(sure);
      return KeyEventResult.handled;
    }
    if (_reveals.contains(event.logicalKey) &&
        widget.onReveal != null &&
        node.hasPrimaryFocus) {
      widget.onReveal!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    includeSemantics: false,
    onKeyEvent: _onKey,
    child: widget.child,
  );
}

int? _confidenceOf(KeyEvent event) {
  final key = event.logicalKey;
  // Other alphabets have no G, U, F and S, so there the place counts.
  return _letters[key] ??
      (key.keyId > 0x7f ? _letterPlaces[event.physicalKey] : null);
}

final _letters = {
  LogicalKeyboardKey.keyG: 25,
  LogicalKeyboardKey.keyU: 50,
  LogicalKeyboardKey.keyF: 75,
  LogicalKeyboardKey.keyS: 95,
};

final _letterPlaces = {
  PhysicalKeyboardKey.keyG: 25,
  PhysicalKeyboardKey.keyU: 50,
  PhysicalKeyboardKey.keyF: 75,
  PhysicalKeyboardKey.keyS: 95,
};

final _reveals = {
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
};

final _grades = {
  LogicalKeyboardKey.digit1: 1,
  LogicalKeyboardKey.digit2: 2,
  LogicalKeyboardKey.digit3: 3,
  LogicalKeyboardKey.digit4: 4,
  LogicalKeyboardKey.numpad1: 1,
  LogicalKeyboardKey.numpad2: 2,
  LogicalKeyboardKey.numpad3: 3,
  LogicalKeyboardKey.numpad4: 4,
};

/// For keyboards where digits need Shift.
final _places = {
  PhysicalKeyboardKey.digit1: 1,
  PhysicalKeyboardKey.digit2: 2,
  PhysicalKeyboardKey.digit3: 3,
  PhysicalKeyboardKey.digit4: 4,
};
