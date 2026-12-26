const _accented = 'àáâãäåāăąçćčďèéêëēęěìíîïīłñńňòóôõöøōőŕřśšťùúûüūůűýÿźžż';
const _plain = 'aaaaaaaaacccdeeeeeeeiiiiilnnnoooooooorrsstuuuuuuuyyzzz';

/// [text] in lower case and without accents. Every code unit stays in its
/// place, so positions in the result apply to [text].
String _fold(String text) {
  final buffer = StringBuffer();
  for (final unit in text.codeUnits) {
    final char = String.fromCharCode(unit);
    // Some letters become two when lowered.
    final lower = char.toLowerCase();
    final letter = lower.length == 1 ? lower : char;
    final at = _accented.indexOf(letter);
    buffer.write(at < 0 ? letter : _plain[at]);
  }
  return buffer.toString();
}

/// Where [query] first occurs in [text], ignoring case and accents, or null.
({int start, int end})? findMatch(String text, String query) {
  if (query.isEmpty) return null;
  final start = _fold(text).indexOf(_fold(query));
  return start < 0 ? null : (start: start, end: start + query.length);
}

/// Whether [text] contains [query], ignoring case and accents. An empty query
/// matches everything.
bool textMatches(String text, String query) =>
    query.isEmpty || findMatch(text, query) != null;
