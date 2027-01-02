import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/borrd_theme.dart';
import 'ui.dart';

/// `#e0115f`
String hexOf(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

/// Reads `#e0115f` or `e0115f`.
Color? readHex(String text) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
  return match == null
      ? null
      : Color(0xff000000 | int.parse(match[1]!, radix: 16));
}

/// Mixes any colour: an area to point at, sliders for a keyboard or a screen
/// reader, and a code to type.
class ColourMixer extends StatefulWidget {
  const ColourMixer({
    super.key,
    required this.colour,
    required this.onChanged,
    this.onDone,
  });

  final Color colour;

  /// Called with every step along the way.
  final ValueChanged<Color> onChanged;

  /// Called when a drag ends or the code is submitted.
  final VoidCallback? onDone;

  @override
  State<ColourMixer> createState() => _ColourMixerState();
}

class _ColourMixerState extends State<ColourMixer> {
  // Kept apart from the colour, since grey has no hue to go back to.
  late HSLColor _colour = HSLColor.fromColor(widget.colour);
  late final _code = TextEditingController(text: hexOf(widget.colour));
  bool _typo = false;

  @override
  void didUpdateWidget(ColourMixer old) {
    super.didUpdateWidget(old);
    if (hexOf(widget.colour) == hexOf(_colour.toColor())) return;
    _colour = HSLColor.fromColor(widget.colour);
    _typo = false;
    // The text box would not expect a change while it is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _code.text = hexOf(_colour.toColor());
    });
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _pick(HSLColor colour, {bool typed = false}) {
    setState(() {
      _colour = colour;
      _typo = false;
      if (!typed) _code.text = hexOf(colour.toColor());
    });
    widget.onChanged(colour.toColor());
  }

  void _type(String text) {
    final colour = readHex(text);
    if (colour == null) {
      setState(() => _typo = true);
    } else {
      _pick(HSLColor.fromColor(colour), typed: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final now = _colour.toColor();
    String percent(double value) => '${(value * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _Area(
          colour: _colour,
          onPicked: _pick,
          onDone: () => widget.onDone?.call(),
        ),
        _slider(
          'Hue',
          _colour.hue,
          360,
          (value) => '${value.round()}°',
          _colour.withHue,
        ),
        _slider(
          'Saturation',
          _colour.saturation,
          1,
          percent,
          _colour.withSaturation,
        ),
        _slider(
          'Lightness',
          _colour.lightness,
          1,
          percent,
          _colour.withLightness,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 12,
          children: [
            Expanded(
              child: Field(
                label: 'Colour code',
                child: TextInput(
                  controller: _code,
                  hint: hexOf(now),
                  onChanged: _type,
                  onSubmitted: (_) => widget.onDone?.call(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BesideInput(
                child: Framed(
                  color: now,
                  borderColor: tokens.line,
                  radius: tokens.r2,
                  child: const SizedBox.square(dimension: 42),
                ),
              ),
            ),
          ],
        ),
        if (_typo)
          Text(
            'A colour code has six digits or letters from a to f, such as '
            '${hexOf(now)}.',
            style: body(context, size: 13.6),
          ),
      ],
    );
  }

  Widget _slider(
    String label,
    double value,
    double max,
    String Function(double) say,
    HSLColor Function(double) change,
  ) {
    final tokens = BorrdTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            '$label · ${say(value)}',
            style: body(context, size: 14.4),
          ),
        ),
        MergeSemantics(
          child: Semantics(
            label: label,
            child: Material(
              type: MaterialType.transparency,
              child: Slider(
                value: value.clamp(0, max),
                max: max,
                activeColor: tokens.ink,
                inactiveColor: tokens.line,
                semanticFormatterCallback: say,
                onChanged: (value) => _pick(change(value)),
                onChangeEnd: (_) => widget.onDone?.call(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Every shade of one hue: more colour to the right, more light to the top. A
/// screen reader has the sliders, which do the same.
class _Area extends StatelessWidget {
  const _Area({
    required this.colour,
    required this.onPicked,
    required this.onDone,
  });

  final HSLColor colour;
  final ValueChanged<HSLColor> onPicked;
  final VoidCallback onDone;

  static const _height = 150.0;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final shade = HSVColor.fromColor(colour.toColor());
    final pure = HSVColor.fromAHSV(1, colour.hue, 1, 1).toColor();
    return LayoutBuilder(
      builder: (context, box) {
        void pick(Offset at) {
          final picked = HSLColor.fromColor(
            HSVColor.fromAHSV(
              1,
              colour.hue,
              (at.dx / box.maxWidth).clamp(0, 1),
              1 - (at.dy / _height).clamp(0.0, 1.0),
            ).toColor(),
          );
          onPicked(picked.withHue(colour.hue));
        }

        return ExcludeSemantics(
          child: RawGestureDetector(
            key: const Key('colour area'),
            behavior: HitTestBehavior.opaque,
            gestures: {
              // Takes the finger at once, or the dialog would scroll.
              _Drag: GestureRecognizerFactoryWithHandlers<_Drag>(
                _Drag.new,
                (drag) => drag
                  ..onDown = ((d) => pick(d.localPosition))
                  ..onUpdate = ((d) => pick(d.localPosition))
                  ..onEnd = ((_) => onDone())
                  ..onCancel = onDone,
              ),
            },
            child: Framed(
              borderColor: tokens.line,
              radius: tokens.r2,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tokens.r2),
                child: SizedBox(
                  height: _height,
                  child: CustomPaint(
                    painter: _Shades(
                      pure,
                      Offset(shade.saturation, 1 - shade.value),
                      colour.toColor(),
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

class _Drag extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _Shades extends CustomPainter {
  const _Shades(this.pure, this.at, this.now);

  final Color pure, now;

  /// Where [now] is, from 0 to 1.
  final Offset at;

  @override
  void paint(Canvas canvas, Size size) {
    const white = Color(0xffffffff), black = Color(0xff000000);
    final all = Offset.zero & size;
    canvas
      ..drawRect(
        all,
        Paint()
          ..shader = LinearGradient(colors: [white, pure]).createShader(all),
      )
      ..drawRect(
        all,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [black.withValues(alpha: 0), black],
          ).createShader(all),
      );
    final center = Offset(
      (at.dx * size.width).clamp(10, size.width - 10),
      (at.dy * size.height).clamp(10, size.height - 10),
    );
    canvas
      ..drawCircle(center, 10, Paint()..color = black)
      ..drawCircle(center, 9, Paint()..color = white)
      ..drawCircle(center, 7, Paint()..color = now);
  }

  @override
  bool shouldRepaint(_Shades old) =>
      old.pure != pure || old.at != at || old.now != now;
}
