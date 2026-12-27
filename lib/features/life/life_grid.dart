import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../theme/borrd_theme.dart';
import '../../theme/tokens.dart';
import '../../ui/ui.dart';
import 'life_weeks.dart';

/// Where each week is drawn: one line of 52 squares a year, or two lines of 26
/// on phones. Squares have whole pixel sizes, so columns stay aligned.
class GridGeometry {
  factory GridGeometry({
    required double width,
    required int years,
    required bool phone,
    required double textScale,
  }) {
    final perLine = phone ? 26 : 52;
    final label = phone ? 0.0 : (28 * textScale).ceilToDouble();
    const gap = 2.0;
    final pitch = max(3.0, ((width - label + gap) / perLine).floorToDouble());
    // On phones the age stands above its row, otherwise beside it.
    final head = phone ? (18 * textScale).ceilToDouble() : 0.0;
    final tops = <double>[];
    var y = 0.0;
    for (var age = 0; age < years; age++) {
      if (age % 5 == 0) y += head;
      tops.add(y);
      y += pitch * (52 ~/ perLine) + (phone ? 4 : 0);
    }
    return GridGeometry._(
      width: width,
      height: y,
      perLine: perLine,
      pitch: pitch,
      cell: pitch - gap,
      left: label + max(0, (width - label - pitch * perLine + gap) / 2),
      head: head,
      textScale: textScale,
      tops: tops,
    );
  }

  GridGeometry._({
    required this.width,
    required this.height,
    required this.perLine,
    required this.pitch,
    required this.cell,
    required this.left,
    required this.head,
    required this.textScale,
    required this.tops,
  });

  @visibleForTesting
  GridGeometry copyWith({double? left, double? textScale}) => GridGeometry._(
    width: width,
    height: height,
    perLine: perLine,
    pitch: pitch,
    cell: cell,
    left: left ?? this.left,
    head: head,
    textScale: textScale ?? this.textScale,
    tops: tops,
  );

  final double width, height, pitch, cell, left, head, textScale;
  final int perLine;

  /// The top of each year's first line.
  final List<double> tops;

  Rect rect(int age, int index) => Rect.fromLTWH(
    left + (index % perLine) * pitch,
    tops[age] + (index ~/ perLine) * pitch,
    cell,
    cell,
  );

  /// The square at [at], as `age * 52 + index`, counting the gap after it.
  int? hit(Offset at) {
    final column = ((at.dx - left) / pitch).floor();
    if (column < 0 || column >= perLine) return null;
    for (var age = 0; age < tops.length; age++) {
      final line = ((at.dy - tops[age]) / pitch).floor();
      if (line >= 0 && line < 52 ~/ perLine) {
        return age * 52 + line * perLine + column;
      }
    }
    return null;
  }
}

/// The weeks of a life as one control with a selected week. Tap a square, or
/// focus it and use the arrow keys.
class LifeGrid extends StatefulWidget {
  const LifeGrid({
    super.key,
    required this.life,
    required this.selected,
    required this.onSelected,
    required this.describe,
  });

  final LifeWeeks life;

  /// `age * 52 + index` of the selected square.
  final int selected;

  final ValueChanged<int> onSelected;

  /// What a screen reader says about a square.
  final String Function(int cell) describe;

  @override
  State<LifeGrid> createState() => LifeGridState();
}

class LifeGridState extends State<LifeGrid> {
  final _focus = FocusNode(debugLabel: 'life grid');
  bool _ring = false;
  late GridGeometry geometry;

  /// The selection, ahead of [LifeGrid.selected] when keys repeat faster than
  /// frames.
  late int _at = widget.selected;

  int get _last => widget.life.rows.length * 52 - 1;

  @override
  void didUpdateWidget(LifeGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _at = widget.selected;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _select(int cell) {
    final to = cell.clamp(0, _last);
    _at = to;
    widget.onSelected(to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.findRenderObject()?.showOnScreen(
        rect: geometry.rect(to ~/ 52, to % 52).inflate(24),
      );
    });
  }

  /// Moves [years] rows up or down, staying in the column.
  void _years(int years) {
    final age = (_at ~/ 52 + years).clamp(0, _last ~/ 52);
    _select(age * 52 + _at % 52);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final at = _at;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _select(at - 1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _select(at + 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      // One line up, which on phones is half a year.
      if (at >= geometry.perLine) _select(at - geometry.perLine);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      if (at + geometry.perLine <= _last) _select(at + geometry.perLine);
    } else if (key == LogicalKeyboardKey.home) {
      _select(at - at % 52);
    } else if (key == LogicalKeyboardKey.end) {
      _select(at - at % 52 + 51);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _years(-10);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _years(10);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final life = widget.life;
    final tokens = BorrdTheme.of(context);
    final at = widget.selected;
    return LayoutBuilder(
      builder: (context, box) {
        geometry = GridGeometry(
          width: box.maxWidth,
          years: life.rows.length,
          phone: ScreenSize.of(context) == ScreenSize.phone,
          textScale: MediaQuery.textScalerOf(context).scale(1),
        );
        return Semantics(
          container: true,
          focusable: true,
          focused: _ring,
          label: 'Life in weeks, ${life.lived} of ${life.total} weeks lived',
          value: widget.describe(at),
          increasedValue: widget.describe(min(at + 1, _last)),
          decreasedValue: widget.describe(max(at - 1, 0)),
          onIncrease: () => _select(_at + 1),
          onDecrease: () => _select(_at - 1),
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Next year'): () => _years(1),
            const CustomSemanticsAction(label: 'Previous year'): () =>
                _years(-1),
          },
          child: Focus(
            focusNode: _focus,
            includeSemantics: false,
            onKeyEvent: _onKey,
            onFocusChange: (on) => setState(() => _ring = on),
            child: GestureDetector(
              excludeFromSemantics: true,
              onTapUp: (tap) {
                _focus.requestFocus();
                final cell = geometry.hit(tap.localPosition);
                if (cell != null) {
                  _at = cell;
                  widget.onSelected(cell);
                }
              },
              child: FocusRing(
                visible: _ring,
                // Thousands of squares, drawn again only when they change.
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(box.maxWidth, geometry.height),
                    painter: GridPainter(
                      life: life,
                      geometry: geometry,
                      selected: at,
                      tokens: tokens,
                      labelStyle: body(context, size: 11.2, color: tokens.mute),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

@visibleForTesting
class GridPainter extends CustomPainter {
  GridPainter({
    required this.life,
    required this.geometry,
    required this.selected,
    required this.tokens,
    required this.labelStyle,
  });

  final LifeWeeks life;
  final GridGeometry geometry;
  final int selected;
  final StyleTokens tokens;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = tokens.ink;
    final accent = Paint()..color = tokens.accent;
    final line = Paint()
      ..color = tokens.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final radius = Radius.circular(min(2, geometry.cell / 4));
    final now = life.current;
    for (var age = 0; age < life.rows.length; age++) {
      if (age % 5 == 0) _label(canvas, age);
      for (final cell in life.rows[age]) {
        final square = RRect.fromRectAndRadius(
          geometry.rect(age, cell.index),
          radius,
        );
        if (cell == now) {
          canvas.drawRRect(square, accent);
        } else if (cell.week < life.lived) {
          canvas.drawRRect(square, ink);
        } else {
          canvas.drawRRect(square.deflate(0.5), line);
        }
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        geometry.rect(selected ~/ 52, selected % 52).inflate(2),
        const Radius.circular(3),
      ),
      Paint()
        ..color = tokens.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  void _label(Canvas canvas, int age) {
    final phone = geometry.head > 0;
    final text = TextPainter(
      text: TextSpan(text: phone ? 'Age $age' : '$age', style: labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(geometry.textScale),
    )..layout();
    final top = geometry.tops[age];
    text.paint(
      canvas,
      phone
          ? Offset(geometry.left, top - text.height - 1)
          : Offset(
              geometry.left - text.width - 6,
              top + (geometry.cell - text.height) / 2,
            ),
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(GridPainter old) =>
      life != old.life ||
      selected != old.selected ||
      tokens != old.tokens ||
      labelStyle != old.labelStyle ||
      geometry.width != old.geometry.width ||
      geometry.height != old.geometry.height ||
      geometry.left != old.geometry.left ||
      geometry.textScale != old.geometry.textScale;
}
