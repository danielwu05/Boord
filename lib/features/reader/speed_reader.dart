import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart' show TextPlace;
import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'speed.dart';

final speedSettingsProvider = NotifierProvider<SpeedChoice, SpeedSettings>(
  SpeedChoice.new,
);

/// How fast the user reads on this device.
class SpeedChoice extends Notifier<SpeedSettings> {
  static const _key = 'speed reader';

  @override
  SpeedSettings build() {
    try {
      return SpeedSettings.fromJson(
        jsonDecode(ref.watch(storeProvider).deviceValue(_key) ?? 'null'),
      );
    } catch (_) {
      return const SpeedSettings();
    }
  }

  void set(SpeedSettings settings) {
    state = settings;
    try {
      ref.read(storeProvider).setDeviceValue(_key, jsonEncode(settings));
    } catch (_) {
      // It lasts until the app closes.
    }
  }
}

/// Shows a book word by word, from [start] on.
class SpeedReader extends ConsumerStatefulWidget {
  const SpeedReader({
    super.key,
    required this.start,
    required this.parts,
    required this.textOf,
    required this.onPlace,
    required this.onDone,
  });

  final TextPlace start;
  final int parts;
  final Future<String> Function(int part) textOf;

  /// Gets the place of each word that is shown.
  final ValueChanged<TextPlace> onPlace;
  final VoidCallback onDone;

  @override
  ConsumerState<SpeedReader> createState() => _SpeedReaderState();
}

class _SpeedReaderState extends ConsumerState<SpeedReader> {
  late int _part = widget.start.part;
  String _text = '';
  List<SpeedWord> _words = const [];
  int _at = 0;
  Timer? _timer;
  bool _loading = true, _settings = false, _failed = false;
  int _round = 0;

  bool get _plays => _timer != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load(widget.start.part, widget.start.at));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Goes to the first part from [part] on that has words.
  Future<void> _load(int part, int at, {bool play = false}) async {
    final round = ++_round;
    setState(() => _loading = true);
    try {
      var next = part, from = at;
      while (next < widget.parts) {
        final text = await widget.textOf(next);
        if (!mounted || round != _round) return;
        final words = speedWords(
          text,
          split: ref.read(speedSettingsProvider).split,
        );
        if (words.isNotEmpty) {
          setState(() {
            _part = next;
            _text = text;
            _words = words;
            _at = _wordAt(from);
            _loading = _failed = false;
          });
          _tell();
          if (play) _play();
          return;
        }
        next++;
        from = 0;
      }
      setState(() {
        _loading = false;
        _stop();
      });
    } catch (_) {
      if (!mounted || round != _round) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// The last word that starts at or before the character [at].
  int _wordAt(int at) {
    final after = _words.indexWhere((word) => word.at > at);
    final found = after < 0 ? _words.length - 1 : max(0, after - 1);
    // Its first piece.
    return _words.indexWhere((word) => word.at == _words[found].at);
  }

  void _tell() => widget.onPlace(TextPlace(_part, _words[_at].at));

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _play() {
    if (_words.isEmpty) return;
    _timer?.cancel();
    setState(() {
      _timer = Timer(
        ref.read(speedSettingsProvider).timeFor(_words[_at]),
        _next,
      );
    });
  }

  void _next() {
    if (_at + 1 < _words.length) {
      _at++;
      _tell();
      _play();
    } else if (_part + 1 < widget.parts) {
      _stop();
      unawaited(_load(_part + 1, 0, play: true));
    } else {
      setState(_stop);
    }
  }

  void _go(int word) {
    if (_words.isEmpty) return;
    setState(() => _at = word.clamp(0, _words.length - 1));
    _tell();
    if (_plays) _play();
  }

  void _change(SpeedSettings settings) {
    final split = ref.read(speedSettingsProvider).split != settings.split;
    ref.read(speedSettingsProvider.notifier).set(settings);
    setState(() {
      if (!split || _words.isEmpty) return;
      final at = _words[_at].at;
      _words = speedWords(_text, split: settings.split);
      _at = _wordAt(at);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final settings = ref.watch(speedSettingsProvider);
    final quiet = body(context, size: 13.6, color: tokens.mute);
    final word = _words.isEmpty ? null : _words[_at];
    final left = _words.length - _at;
    final seconds = (left / settings.wpm * 60).ceil();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Block(
            title: 'Speed reader',
            trailing: Btn(
              'Back to the book',
              small: true,
              onPressed: widget.onDone,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                if (_failed)
                  const Empty('The text of this part could not be read.')
                else if (_loading)
                  const Empty('Getting the text…')
                else if (word == null)
                  const Empty(
                    'There is no text from here on. A scanned book holds only '
                    'pictures of its pages.',
                  )
                else ...[
                  _Word(word),
                  Semantics(
                    label: 'Playback',
                    container: true,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        IconBtn(
                          Icons.keyboard_double_arrow_left,
                          label: 'Previous sentence',
                          onPressed: () =>
                              _go(speedSentence(_words, _at, next: false)),
                        ),
                        IconBtn(
                          Icons.chevron_left,
                          label: 'Previous word',
                          onPressed: () => _go(_at - 1),
                        ),
                        Btn(
                          _plays ? 'Pause' : 'Play',
                          primary: true,
                          onPressed: () => _plays ? setState(_stop) : _play(),
                        ),
                        IconBtn(
                          Icons.chevron_right,
                          label: 'Next word',
                          onPressed: () => _go(_at + 1),
                        ),
                        IconBtn(
                          Icons.keyboard_double_arrow_right,
                          label: 'Next sentence',
                          onPressed: () =>
                              _go(speedSentence(_words, _at, next: true)),
                        ),
                      ],
                    ),
                  ),
                  ProgressBar(_at / _words.length, label: 'In this part'),
                  Text(
                    'Word ${_at + 1} of ${_words.length} · about '
                    '${seconds < 90 ? '$seconds s' : '${(seconds / 60).round()} min'} '
                    'left in this part',
                    textAlign: TextAlign.center,
                    style: quiet,
                  ),
                ],
                _Stepper(
                  label: 'Speed',
                  value: '${settings.wpm} words a minute',
                  onLess: settings.wpm <= 100
                      ? null
                      : () =>
                            _change(settings.copyWith(wpm: settings.wpm - 25)),
                  onMore: settings.wpm >= 1000
                      ? null
                      : () =>
                            _change(settings.copyWith(wpm: settings.wpm + 25)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Btn(
                    _settings ? 'Fewer settings' : 'More settings',
                    small: true,
                    onPressed: () => setState(() => _settings = !_settings),
                  ),
                ),
                if (_settings) ...[
                  for (final (label, value, change) in [
                    (
                      'Pause after commas',
                      settings.comma,
                      (double v) => settings.copyWith(comma: v),
                    ),
                    (
                      'Pause after full stops',
                      settings.stop,
                      (double v) => settings.copyWith(stop: v),
                    ),
                  ])
                    _Stepper(
                      label: label,
                      value: value == 1
                          ? 'No extra pause'
                          : '$value times as long',
                      onLess: value <= 1
                          ? null
                          : () => _change(change(value - 0.25)),
                      onMore: value >= 4
                          ? null
                          : () => _change(change(value + 0.25)),
                    ),
                  _Stepper(
                    label: 'Show long words in pieces',
                    value: settings.split >= SpeedSettings.never
                        ? 'Never'
                        : 'Over ${settings.split} letters',
                    onLess: settings.split <= 6
                        ? null
                        : () => _change(
                            settings.copyWith(split: settings.split - 1),
                          ),
                    onMore: settings.split >= SpeedSettings.never
                        ? null
                        : () => _change(
                            settings.copyWith(split: settings.split + 1),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A word whose focus letter always stands at the same place.
class _Word extends StatelessWidget {
  const _Word(this.word);

  final SpeedWord word;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final style = display(context, size: 34, weight: FontWeight.w500);
    final focus = word.text.characters.isEmpty ? 0 : word.focus;
    final text = word.text.characters.toList();
    final middle = min(focus, text.length - 1);
    Widget side(Iterable<String> part, Alignment align) => Expanded(
      // The focus letter stands left of the middle, as most of a word is
      // behind it.
      flex: align == Alignment.centerRight ? 2 : 3,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: align,
        child: Text(part.join(), style: style, softWrap: false),
      ),
    );
    return Semantics(
      label: word.text,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
        decoration: BoxDecoration(
          color: tokens.fill,
          borderRadius: BorderRadius.circular(tokens.r2),
        ),
        child: Row(
          children: [
            side(text.take(middle), Alignment.centerRight),
            Text(
              text[middle],
              style: style.copyWith(
                color: tokens.accent,
                fontWeight: FontWeight.w800,
              ),
            ),
            side(text.skip(middle + 1), Alignment.centerLeft),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
  });

  final String label, value;
  final VoidCallback? onLess, onMore;

  @override
  Widget build(BuildContext context) => ListRow(
    text: label,
    sub: value,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        IconBtn(
          Icons.remove,
          small: true,
          label: 'Less: $label',
          onPressed: onLess,
        ),
        IconBtn(
          Icons.add,
          small: true,
          label: 'More: $label',
          onPressed: onMore,
        ),
      ],
    ),
  );
}
