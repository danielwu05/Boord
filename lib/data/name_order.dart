/// Orders names as a reader expects: ignoring case and accents first, then with
/// them, so that "Algebra" comes right before "Álgebra". 0 only for names that
/// are equal without regard to case.
int compareNames(String a, String b) {
  final lowerA = a.toLowerCase();
  final lowerB = b.toLowerCase();
  final order = _plain(lowerA).compareTo(_plain(lowerB));
  return order != 0 ? order : lowerA.compareTo(lowerB);
}

/// [text], in lower case, without the accents of Latin letters.
String _plain(String text) {
  if (!text.codeUnits.any((unit) => unit > 0x7f)) return text;
  return text.replaceAllMapped(
    _beyondAscii,
    (match) => _isAccent(match[0]!) ? '' : _letters[match[0]] ?? match[0]!,
  );
}

final _beyondAscii = RegExp(r'[^\x00-\x7f]');

/// Whether [char] is an accent on the letter before it.
bool _isAccent(String char) {
  final unit = char.codeUnitAt(0);
  return unit >= 0x300 && unit <= 0x36f;
}

final _letters = {
  for (final MapEntry(key: plain, value: accented) in _accented.entries)
    for (final letter in accented.split('')) letter: plain,
};

const _accented = {
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'ae': 'æ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ðďđḋḍḏḑḓ',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ĥħȟḣḥḧḩḫẖ',
  'i': 'ìíîïĩīĭįıǐȉȋḭḯỉị',
  'ij': 'ĳ',
  'j': 'ĵǰ',
  'k': 'ķĸǩḱḳḵ',
  'l': 'ĺļľŀłḷḹḻḽ',
  'm': 'ḿṁṃ',
  'n': 'ñńņňŉŋǹṅṇṉṋ',
  'o': 'òóôõöøōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợ',
  'oe': 'œ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšſșṡṣṥṧṩ',
  'ss': 'ß',
  't': 'ţťŧțṫṭṯṱẗ',
  'th': 'þ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
};
