import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/settings.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../theme/styles.dart';
import '../../ui/ui.dart';
import 'accent_input.dart';
import 'save_settings.dart';
import 'style_grid.dart';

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

/// Picks a custom accent: the colours of the nine styles, three sliders, or a
/// typed code. The app changes along with it.
class ColourPicker extends ConsumerStatefulWidget {
  const ColourPicker({super.key});

  @override
  ConsumerState<ColourPicker> createState() => _ColourPickerState();
}

class _ColourPickerState extends ConsumerState<ColourPicker> {
  late final SaveSoon _saveSoon;
  Object? _problem;
  late final Repo<Settings> _repo;
  late final TextEditingController _code;
  late HSLColor _colour;

  /// Whether [_colour] is a custom accent rather than the style's own.
  late bool _custom;
  bool _typo = false;

  /// The mode on screen, whose accents are offered.
  late Brightness _brightness;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _saveSoon = SaveSoon(
      unsaved: ref.read(unsavedProvider),
      onProblem: (problem) {
        if (mounted && problem != _problem) setState(() => _problem = problem);
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = BorrdTheme.of(context);
    _brightness = tokens.background.computeLuminance() < 0.5
        ? Brightness.dark
        : Brightness.light;
    if (_started) return;
    _started = true;
    _repo = ref.read(settingsRepoProvider);
    final accent = ref.read(settingsProvider).accent;
    _custom = accent != null;
    _colour = HSLColor.fromColor(accent ?? tokens.accent);
    _code = TextEditingController(text: hexOf(accent ?? tokens.accent));
  }

  @override
  void dispose() {
    _saveSoon.dispose();
    _code.dispose();
    super.dispose();
  }

  void _pick(HSLColor colour, {bool typed = false}) {
    setState(() {
      _colour = colour;
      _custom = true;
      _typo = false;
      if (!typed) _code.text = hexOf(colour.toColor());
    });
    final accent = colour.toColor();
    _saveSoon(
      () => saveSettings(
        _repo,
        'Changed the accent to ${hexOf(accent)}',
        (s) => s.copyWith(accent: accent),
      ),
    );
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
        _presets(now),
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
                  onSubmitted: (_) => _saveSoon.flush(),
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
        AccentWarning(_custom ? now : null),
        if (_problem != null) NotSaved(_problem),
      ],
    );
  }

  /// The accents of the nine styles, each once.
  Widget _presets(Color now) {
    final tokens = BorrdTheme.of(context);
    final presets = {
      for (final id in StyleId.values.reversed)
        resolveStyle(id: id, brightness: _brightness).accent: id,
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: colour, value: id)
            in presets.entries.toList().reversed)
          Pressable(
            onTap: () {
              _pick(HSLColor.fromColor(colour));
              _saveSoon.flush();
            },
            label: 'The colour of ${styleNames[id]!.$1}',
            selected: hexOf(colour) == hexOf(now),
            minSize: 44,
            radius: tokens.r2,
            builder: (context, active) => Framed(
              borderColor: hexOf(colour) == hexOf(now)
                  ? tokens.ink
                  : (active ? tokens.mute : tokens.line),
              borderWidth: 2,
              radius: tokens.r2,
              padding: const EdgeInsets.all(8),
              child: Dot(color: colour, size: 24),
            ),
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
                onChangeEnd: (_) => _saveSoon.flush(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
