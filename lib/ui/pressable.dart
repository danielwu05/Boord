import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';

/// Anything that can be tapped. It works with touch, mouse and keyboard, shows
/// a ring while it has keyboard focus, and is at least [minSize] on each side.
/// Holding a key down counts as one press.
///
/// With [onTap] null it is plain content, unless [button] is set: then it is
/// announced as a disabled control.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.builder,
    this.button = true,
    this.label,
    this.selected,
    this.checked,
    this.expanded,
    this.minSize = 36,
    this.radius = 0,
    this.ringInside = false,
    this.autofocus = false,
  });

  final VoidCallback? onTap;

  /// `active` is true while the pointer is over it or presses it.
  final Widget Function(BuildContext context, bool active) builder;

  final bool button;

  /// Replaces the text inside for screen readers.
  final String? label;

  final bool? selected, checked, expanded;
  final double minSize;

  /// Corner radius of the focus ring.
  final double radius;

  /// Draws the focus ring inside, for controls that touch each other.
  final bool ringInside;

  final bool autofocus;

  /// Whether [context] is inside something that already reacts to taps.
  static bool isInside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InsidePressable>()?.enabled ??
      false;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _focused = false, _hovered = false, _pressed = false;

  late final _focus = FocusNode(debugLabel: 'Pressable', onKeyEvent: _onKey);

  static final _keys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.select,
  };

  /// Swallows the repeats that a held key sends, which would press again.
  /// Those for something inside, such as a text field, pass.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) =>
      event is KeyRepeatEvent &&
          node.hasPrimaryFocus &&
          _keys.contains(event.logicalKey)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  late final _actions = <Type, Action<Intent>>{
    ActivateIntent: CallbackAction<ActivateIntent>(
      onInvoke: (_) => widget.onTap?.call(),
    ),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
      onInvoke: (_) => widget.onTap?.call(),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final announced = enabled || widget.button;
    Widget child = _InsidePressable(
      enabled: enabled || Pressable.isInside(context),
      child: Builder(
        builder: (context) =>
            widget.builder(context, enabled && (_hovered || _pressed)),
      ),
    );
    if (widget.label != null) child = ExcludeSemantics(child: child);
    return Semantics(
      container: announced,
      button: announced && widget.button && widget.checked == null
          ? true
          : null,
      enabled: announced ? enabled : null,
      label: widget.label,
      selected: widget.selected,
      checked: widget.checked,
      expanded: widget.expanded,
      child: FocusableActionDetector(
        enabled: enabled,
        focusNode: _focus,
        autofocus: widget.autofocus,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        actions: _actions,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        onShowHoverHighlight: (on) => setState(() => _hovered = on),
        child: GestureDetector(
          behavior: enabled ? HitTestBehavior.opaque : null,
          onTap: widget.onTap,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          child: FocusRing(
            visible: _focused && enabled,
            radius: widget.radius,
            inside: widget.ringInside,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: widget.minSize,
                minHeight: widget.minSize,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _InsidePressable extends InheritedWidget {
  const _InsidePressable({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_InsidePressable old) => enabled != old.enabled;
}

/// The outline of the control that has keyboard focus. It is drawn around the
/// child, or [inside] it, and takes no space.
class FocusRing extends StatelessWidget {
  const FocusRing({
    super.key,
    required this.visible,
    this.radius = 0,
    this.inside = false,
    required this.child,
  });

  final bool visible, inside;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: visible
        ? _RingPainter(BorrdTheme.of(context).accent, radius, inside ? -3 : 2)
        : null,
    child: child,
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color, this.radius, this.offset);

  final Color color;
  final double radius, offset;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 3.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(offset + width / 2),
        Radius.circular(radius == 0 ? 0 : radius + offset),
      ).scaleRadii(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      color != old.color || radius != old.radius || offset != old.offset;
}

/// Lets a small child be tapped on an area at least 36 px on each side, as far
/// as the parent's own area reaches.
class HitSlop extends SingleChildRenderObjectWidget {
  const HitSlop({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHitSlop();
}

class _RenderHitSlop extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final area = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width < 36 ? 36 : size.width,
      height: size.height < 36 ? 36 : size.height,
    );
    if (size.isEmpty || !area.contains(position)) return false;
    return super.hitTest(result, position: size.center(Offset.zero));
  }
}
