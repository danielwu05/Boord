const _accented = 'àáâãäåāăąçćčďèéêëēęěìíîïīłñńňòóôõöøōőŕřśšťùúûüūůűýÿźžż';
const _plain = 'aaaaaaaaacccdeeeeeeeiiiiilnnnoooooooorrsstuuuuuuuyyzzz';

/// The plain letter for the code unit of an accented one.
final _plainOf = {
  for (var i = 0; i < _accented.length; i++)
    _accented.codeUnitAt(i): _plain.codeUnitAt(i),
};

/// [text] in lower case and without accents. Every code unit stays in its
/// place, so positions in the result apply to [text].
///
/// Search calls this for thousands of texts per letter, so it works on code
/// units and makes no string per letter.
String _fold(String text) {
  final lower = _lower(text);
  List<int>? units;
  for (var i = 0; i < lower.length; i++) {
    final unit = lower.codeUnitAt(i);
    if (unit < 0x80) continue;
    final plain = _plainOf[unit];
    if (plain != null) (units ??= lower.codeUnits.toList())[i] = plain;
  }
  return units == null ? lower : String.fromCharCodes(units);
}

String _lower(String text) {
  final lower = text.toLowerCase();
  if (lower.length == text.length) return lower;
  // Some letters become two when lowered. Those stay as they are.
  final buffer = StringBuffer();
  for (final unit in text.codeUnits) {
    final char = String.fromCharCode(unit);
    final small = char.toLowerCase();
    buffer.write(small.length == 1 ? small : char);
  }
  return buffer.toString();
}

/// The last query, since one is compared with thousands of texts.
String _query = '', _foldedQuery = '';

String _foldQuery(String query) {
  if (query != _query) {
    _foldedQuery = _fold(query);
    _query = query;
  }
  return _foldedQuery;
}

/// Where [query] first occurs in [text], ignoring case and accents, or null.
({int start, int end})? findMatch(String text, String query) {
  if (query.isEmpty) return null;
  final start = _fold(text).indexOf(_foldQuery(query));
  return start < 0 ? null : (start: start, end: start + query.length);
}

/// Whether [text] contains [query], ignoring case and accents. An empty query
/// matches everything.
bool textMatches(String text, String query) =>
    query.isEmpty || findMatch(text, query) != null;
