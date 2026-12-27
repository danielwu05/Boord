import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../shell/registry.dart';
import '../../shell/undo.dart';
import '../../theme/styles.dart';
import '../../ui/ui.dart';
import 'accent_input.dart';
import 'autostart_row.dart';
import 'save_settings.dart';
import 'setting_seg.dart';
import 'style_grid.dart';

class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final changed =
        s.style != StyleId.classic ||
        s.accent != null ||
        s.font != null ||
        s.corners != 1;
    return Block(
      title: 'Appearance and style',
      trailing: changed
          ? Btn(
              'Reset style',
              small: true,
              onPressed: () => _reset(context, ref),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          _Fields([
            SettingSeg(
              label: 'Theme',
              options: const [
                (ThemeMode.system, 'System'),
                (ThemeMode.light, 'Light'),
                (ThemeMode.dark, 'Dark'),
              ],
              value: s.theme,
              onChanged: (value) => ref.changeSettings(switch (value) {
                ThemeMode.system => 'Changed the theme to follow the system',
                ThemeMode.light => 'Changed the theme to light',
                ThemeMode.dark => 'Changed the theme to dark',
              }, (s) => s.copyWith(theme: value)),
            ),
            SettingSeg(
              label: 'Text size',
              options: const [
                (80, '80%'),
                (100, '100%'),
                (130, '130%'),
                (160, '160%'),
              ],
              value: s.textSize,
              onChanged: (value) => ref.changeSettings(
                'Changed the text size to $value%',
                (s) => s.copyWith(textSize: value),
              ),
            ),
            Field(label: 'Open the app on', child: _StartPage(s.startPage)),
          ]),
          const AutostartRow(),
          const Field(label: 'Style', child: StyleGrid()),
          _Fields([
            const Field(label: 'Accent colour', child: AccentInput()),
            Field(
              label: 'Font',
              child: SelectInput<String?>(
                options: [
                  (null, "The style's font"),
                  for (final font in Settings.fonts) (font, font),
                ],
                value: s.font,
                onChanged: (value) => ref.changeSettings(
                  value == null
                      ? "Changed the font to the style's own"
                      : 'Changed the font to $value',
                  (s) => s.copyWith(font: value),
                ),
              ),
            ),
            SettingSeg(
              label: 'Corners',
              options: const [
                (0.0, 'Square'),
                (0.6, 'Small'),
                (1.0, 'Style default'),
                (1.6, 'Round'),
              ],
              value: s.corners,
              onChanged: (value) => ref.changeSettings(
                'Changed the corners',
                (s) => s.copyWith(corners: value),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Goes back to the look of a new install, and offers to undo that.
void _reset(BuildContext context, WidgetRef ref) {
  // `ref` may be gone when the user presses Undo.
  final repo = ref.read(settingsRepoProvider);
  final old = repo.get(Settings.recordId) ?? const Settings();
  final done = ref.changeSettings(
    'Reset the style',
    (s) => s.copyWith(
      style: StyleId.classic,
      accent: null,
      font: null,
      corners: 1,
    ),
  );
  if (!done) return;
  showUndo(
    context,
    'Reset the style.',
    () => saveSettings(
      repo,
      'Brought back the style from before the reset',
      // What was chosen since the reset stays.
      (s) => s.copyWith(
        style: s.style == StyleId.classic ? old.style : s.style,
        accent: s.accent ?? old.accent,
        font: s.font ?? old.font,
        corners: s.corners == 1 ? old.corners : s.corners,
      ),
    ),
  );
}

class _StartPage extends ConsumerWidget {
  const _StartPage(this.value);

  final String value;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SelectInput<String>(
    options: [
      for (final page in ref.watch(pagesProvider))
        if (page.inNavigation) (page.id, page.title),
    ],
    value: value,
    // Where the app opens when the page is not there.
    hint: 'Today',
    onChanged: (value) {
      final title = ref.read(pageProvider(value))?.title;
      ref.changeSettings(
        'Changed the start page to $title',
        (s) => s.copyWith(startPage: value),
      );
    },
  );
}

/// Form fields side by side, as many as fit.
class _Fields extends StatelessWidget {
  const _Fields(this.children);

  final List<Widget> children;

  static const _gap = 16.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final least = MediaQuery.textScalerOf(context).scale(16) * 15;
      final columns = ((box.maxWidth + _gap) / (least + _gap)).floor().clamp(
        1,
        children.length,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var from = 0; from < children.length; from += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: _gap,
              children: [
                for (var i = from; i < from + columns; i++)
                  Expanded(
                    child: i < children.length
                        ? children[i]
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
