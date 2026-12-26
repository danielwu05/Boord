import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'pressable.dart';

/// Text on a single line that ends in "…" when it does not fit, and then opens
/// in full on tap. Text that fits is not tappable.
///
/// With text scaling above 100% it wraps instead of being cut. Inside
/// something tappable it leaves the tap to that: then the tap must lead to
/// the full text, and the author says so with [OpensInFull].
class ExpandableText extends StatefulWidget {
  const ExpandableText(this.text, {super.key, this.style, this.frame});

  final String text;

  /// Merged into the surrounding text style.
  final TextStyle? style;

  /// Wraps the text in a box that is tapped together with it.
  final Widget Function(Widget text)? frame;

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _cut = false, _open = false;

  @override
  void didUpdateWidget(ExpandableText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _open = _cut = false;
  }

  void _report(bool cut) {
    if (_open || cut == _cut) return;
    // The state may not change while painting.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_open && cut != _cut) setState(() => _cut = cut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final wraps = _open || scaler.scale(100) > 100;
    final text = _CutReporter(
      onPaint: _report,
      child: Text(
        widget.text,
        style: widget.style,
        maxLines: wraps ? null : 1,
        overflow: wraps ? TextOverflow.clip : TextOverflow.ellipsis,
      ),
    );
    final canToggle = (_cut || _open) && !Pressable.isInside(context);
    return HitSlop(
      child: Pressable(
        button: canToggle,
        minSize: 0,
        radius: 4,
        expanded: canToggle ? _open : null,
        onTap: canToggle ? () => setState(() => _open = !_open) : null,
        builder: (_, _) => widget.frame?.call(text) ?? text,
      ),
    );
  }
}

/// Marks text that may be cut because the control around it opens the full
/// text somewhere else, for example a row that leads to the item's own page.
///
/// It goes inside the tappable control. Tests fail on cut text without it, so
/// use it only where a tap really shows the whole text.
class OpensInFull extends StatelessWidget {
  const OpensInFull({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Tells at every paint whether the paragraph below it had to cut its text.
///
/// Not at layout: in a box of fixed size the paragraph is laid out again
/// without its parents, but it is never painted without them.
class _CutReporter extends SingleChildRenderObjectWidget {
  const _CutReporter({required this.onPaint, required Text super.child});

  final ValueChanged<bool> onPaint;

  @override
  _RenderCutReporter createRenderObject(BuildContext context) =>
      _RenderCutReporter(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCutReporter renderObject,
  ) => renderObject.onPaint = onPaint;
}

class _RenderCutReporter extends RenderProxyBox {
  _RenderCutReporter(this.onPaint);

  ValueChanged<bool> onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    // Selectable text has more objects between here and the paragraph.
    RenderObject paragraph = child!;
    while (paragraph is RenderObjectWithChildMixin) {
      paragraph = paragraph.child!;
    }
    onPaint((paragraph as RenderParagraph).didExceedMaxLines);
  }
}
