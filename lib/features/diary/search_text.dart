import 'dart:typed_data';

import '../../shell/text_match.dart';

/// A text that is searched many times. It finds what [textMatches] finds, but
/// does the slow part only once.
class SearchText {
  SearchText(this.text) : _units = _simplify(text);

  final String text;
  final Uint16List _units;

  static String _query = '';
  static var _queryUnits = Uint16List(0);

  bool matches(String query) {
    if (query != _query) {
      _queryUnits = _simplify(query);
      _query = query;
    }
    return _contains(_units, _queryUnits);
  }
}

/// Much faster than [String.contains] in a compiled app.
bool _contains(Uint16List text, Uint16List query) {
  if (query.isEmpty) return true;
  final first = query[0], last = text.length - query.length;
  for (var i = 0; i <= last; i++) {
    if (text[i] != first) continue;
    var at = 1;
    while (at < query.length && text[i + at] == query[at]) {
      at++;
    }
    if (at == query.length) return true;
  }
  return false;
}

/// The code units of [text] in lower case and without accents.
Uint16List _simplify(String text) {
  final units = Uint16List(text.length);
  for (var i = 0; i < units.length; i++) {
    final unit = text.codeUnitAt(i);
    units[i] = unit < 0x80
        ? (unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit)
        : _letters[unit] ??= _letterFor(unit);
  }
  return units;
}

/// The code unit that stands for another one, for those met so far.
final _letters = <int, int>{};

/// Asks [textMatches], so that both always treat a letter alike.
int _letterFor(int unit) {
  final char = String.fromCharCode(unit);
  for (var letter = 0x61; letter <= 0x7a; letter++) {
    if (textMatches(char, String.fromCharCode(letter))) return letter;
  }
  final lower = char.toLowerCase();
  return lower.length == 1 ? lower.codeUnitAt(0) : unit;
}
