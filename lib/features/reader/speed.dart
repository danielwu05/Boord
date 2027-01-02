/// What the speed reader shows at a time: a word, or a piece of a long one.
class SpeedWord {
  const SpeedWord(this.text, this.at, this.pause);

  final String text;

  /// Where the word starts in the text.
  final int at;
  final SpeedPause pause;

  /// The letter the eye should rest on.
  int get focus => (text.length - 1) ~/ 3;
}

enum SpeedPause { none, comma, stop }

/// How the speed reader shows words.
class SpeedSettings {
  const SpeedSettings({
    this.wpm = 300,
    this.comma = 1.5,
    this.stop = 2.5,
    this.split = 9,
  });

  /// Anything damaged gets its default.
  factory SpeedSettings.fromJson(Object? json) {
    num read(String key, num or, num min, num max) {
      final value = json is Map ? json[key] : null;
      return value is num && value.isFinite ? value.clamp(min, max) : or;
    }

    return SpeedSettings(
      wpm: read('wpm', 300, 100, 1000).round(),
      comma: read('comma', 1.5, 1, 4).toDouble(),
      stop: read('stop', 2.5, 1, 4).toDouble(),
      split: read('split', 9, 6, never).round(),
    );
  }

  /// The value of [split] that leaves every word whole.
  static const never = 16;

  final int wpm;

  /// How many times longer a word stays that ends in a comma or a full stop.
  final double comma, stop;

  /// Words with more letters than this are shown in pieces.
  final int split;

  Map<String, Object?> toJson() => {
    'wpm': wpm,
    'comma': comma,
    'stop': stop,
    'split': split,
  };

  SpeedSettings copyWith({int? wpm, double? comma, double? stop, int? split}) =>
      SpeedSettings(
        wpm: wpm ?? this.wpm,
        comma: comma ?? this.comma,
        stop: stop ?? this.stop,
        split: split ?? this.split,
      );

  Duration timeFor(SpeedWord word) => Duration(
    microseconds:
        60000000 /
        wpm *
        switch (word.pause) {
          SpeedPause.none => 1,
          SpeedPause.comma => comma,
          SpeedPause.stop => stop,
        } ~/
        1,
  );
}

final _stop = RegExp(r'''[.!?…。！？]["'”’»)\]]*$''');
final _comma = RegExp(r'''[,;:—–、，；：]["'”’»)\]]*$''');
final _core = RegExp(r"^(.*?)([^\p{L}\p{M}\p{N}'’-]*)$", unicode: true);
final _syllable = RegExp(
  '[^aeiouyà-ÿ]*[aeiouyà-ÿ]+(?:[^aeiouyà-ÿ]*\$|[^aeiouyà-ÿ](?=[^aeiouyà-ÿ]))?',
  caseSensitive: false,
);

/// The words of [text], those longer than [split] letters in pieces.
List<SpeedWord> speedWords(String text, {int split = 9}) => [
  for (final match in RegExp(r'\S+').allMatches(text))
    ..._pieces(match[0]!, match.start, split),
];

Iterable<SpeedWord> _pieces(String word, int at, int split) sync* {
  final pause = _stop.hasMatch(word)
      ? SpeedPause.stop
      : _comma.hasMatch(word)
      ? SpeedPause.comma
      : SpeedPause.none;
  final match = _core.firstMatch(word)!;
  final core = match[1]!, end = match[2]!;
  if (split >= SpeedSettings.never || core.length <= split) {
    yield SpeedWord(word, at, pause);
    return;
  }
  var parts = [for (final m in _syllable.allMatches(core)) m[0]!];
  if (parts.join() != core) {
    // Not split inside a character that takes two units.
    final runes = core.runes.toList();
    parts = [
      for (var i = 0; i < runes.length; i += 4)
        String.fromCharCodes(runes.skip(i).take(4)),
    ];
  }
  final pieces = <String>[];
  for (final part in parts) {
    if (pieces.isNotEmpty && (pieces.last + part).length <= 6) {
      pieces.last += part;
    } else {
      pieces.add(part);
    }
  }
  if (pieces.length > 1 && pieces.last.length < 3) {
    final last = pieces.removeLast();
    pieces.last += last;
  }
  for (final (i, piece) in pieces.indexed) {
    final isLast = i == pieces.length - 1;
    yield SpeedWord(
      isLast ? '$piece$end' : '$piece-',
      at,
      isLast ? pause : SpeedPause.none,
    );
  }
}

/// Where the sentence before or after the word [from] starts.
int speedSentence(List<SpeedWord> words, int from, {required bool next}) {
  var found = next ? words.length - 1 : 0;
  for (var i = 1; i < words.length; i++) {
    if (words[i - 1].pause != SpeedPause.stop) continue;
    if (next && i > from) return i;
    if (!next && i < from) found = i;
  }
  return found < 0 ? 0 : found;
}
