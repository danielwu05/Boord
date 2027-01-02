const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', //
  'ndash': '–', 'mdash': '—', 'hellip': '…', 'rarr': '→', 'larr': '←',
  'times': '×', 'middot': '·', 'bull': '•', 'deg': '°', 'plusmn': '±',
  'auml': 'ä', 'ouml': 'ö', 'uuml': 'ü', 'szlig': 'ß', 'eacute': 'é',
  'egrave': 'è', 'agrave': 'à', 'ccedil': 'ç', 'ntilde': 'ñ',
};

/// The text of a piece of HTML: line breaks stay, tags go, and a picture or
/// sound leaves a note that it was there.
String textOfHtml(String html) {
  // Without any of these there is no markup.
  if (!html.contains(RegExp(r'[<&\[]'))) return html.trim();
  return html
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .replaceAll(
        RegExp(
          r'<(style|script)[^>]*>.*?</\1>|<!--.*?-->',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</?(div|p|tr|ul|ol|h[1-6]|hr)\b[^>]*>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n- ')
      .replaceAll(RegExp(r'</td>\s*<td[^>]*>', caseSensitive: false), ' | ')
      .replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '(picture)')
      .replaceAll(RegExp(r'\[sound:[^\]]*\]'), '(sound)')
      .replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), '')
      .replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (match) {
        final name = match[1]!;
        if (!name.startsWith('#')) return _entities[name] ?? match[0]!;
        final code = name.startsWith('#x') || name.startsWith('#X')
            ? int.tryParse(name.substring(2), radix: 16)
            : int.tryParse(name.substring(1));
        return code == null || code == 0 || code > 0x10ffff
            ? match[0]!
            : String.fromCharCode(code);
      })
      .replaceAll(RegExp(r'[ \t\u00a0]+'), ' ')
      .replaceAll(RegExp(r' ?\n ?'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String htmlOfText(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('\n', '<br>');
