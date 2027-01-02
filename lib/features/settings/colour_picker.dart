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
  late Color _colour;

  /// Whether [_colour] is a custom accent rather than the style's own.
  late bool _custom;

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
    _colour = accent ?? tokens.accent;
  }

  @override
  void dispose() {
    _saveSoon.dispose();
    super.dispose();
  }

  void _pick(Color colour) {
    setState(() {
      _colour = colour;
      _custom = true;
    });
    _saveSoon(
      () => saveSettings(
        _repo,
        'Changed the accent to ${hexOf(colour)}',
        (s) => s.copyWith(accent: colour),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = _colour;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _presets(now),
        ColourMixer(colour: _colour, onChanged: _pick, onDone: _saveSoon.flush),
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
              _pick(colour);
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
}
