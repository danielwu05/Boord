import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/sqlite3.dart';

import 'card_file.dart';
import 'html_text.dart';

/// More than any real deck, and little enough to unpack on a phone.
const _mostBytes = 512 << 20;

/// Reads an Anki package (`.apkg` or `.colpkg`) of any version. Cards come out
/// as Anki would show them, without pictures, sounds and styles.
List<FileCard> readAnki(Uint8List bytes) {
  const damaged = CardFileException(
    'This is not an Anki package, or it is damaged.',
  );
  Uint8List? database;
  try {
    final files = ZipDecoder().decodeBytes(bytes).files;
    // The newest format first: a package also has an old one that only asks to
    // update Anki.
    for (final name in [
      'collection.anki21b',
      'collection.anki21',
      'collection.anki2',
    ]) {
      final file = files.where((file) => file.name == name).firstOrNull;
      if (file == null) continue;
      if (file.size > _mostBytes) {
        throw const CardFileException('This Anki package is too big.');
      }
      final content = file.readBytes()!;
      database = name.endsWith('b')
          ? ZstdDecoder().decodeBytes(content, maxOutputSize: _mostBytes)
          : content;
      break;
    }
  } on CardFileException {
    rethrow;
  } catch (_) {
    throw damaged;
  }
  if (database == null) throw damaged;

  // SQLite reads files, not bytes.
  final folder = Directory.systemTemp.createTempSync('borrd-anki');
  try {
    final file = File('${folder.path}${Platform.pathSeparator}c.db')
      ..writeAsBytesSync(database);
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      return _Collection(db).cards();
    } finally {
      db.close();
    }
  } on SqliteException {
    throw damaged;
  } on FormatException {
    throw damaged;
  } finally {
    folder.deleteSync(recursive: true);
  }
}

typedef _Template = ({String question, String answer});
typedef _NoteType = ({
  bool isCloze,
  List<String> fields,
  Map<int, _Template> templates,
});

class _Collection {
  _Collection(this._db) {
    // Anki's own order of names, which SQLite does not know.
    _db.createCollation(
      name: 'unicase',
      function: (a, b) =>
          (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase()),
    );
    final tables = {
      for (final row in _db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        row['name'],
    };
    if (tables.contains('notetypes')) {
      _readTables();
    } else {
      _readJson();
    }
  }

  final Database _db;
  final _types = <int, _NoteType>{};
  final _decks = <int, String>{};

  /// Since 2020.
  void _readTables() {
    for (final row in _db.select('SELECT id, name FROM decks')) {
      _decks[row['id'] as int] = (row['name'] as String).replaceAll(
        '\x1f',
        '::',
      );
    }
    for (final row in _db.select('SELECT id, config FROM notetypes')) {
      final id = row['id'] as int;
      _types[id] = (
        // Field 1 of the message is the kind, and 1 stands for cloze.
        isCloze: _messageOf(row['config']).numbers[1] == 1,
        fields: [
          for (final field in _db.select(
            'SELECT name FROM fields WHERE ntid = ? ORDER BY ord',
            [id],
          ))
            field['name'] as String,
        ],
        templates: {
          for (final template in _db.select(
            'SELECT ord, config FROM templates WHERE ntid = ?',
            [id],
          ))
            if (_messageOf(template['config']).texts case final texts)
              template['ord'] as int: (
                question: texts[1] ?? '',
                answer: texts[2] ?? '',
              ),
        },
      );
    }
  }

  void _readJson() {
    final row = _db.select('SELECT models, decks FROM col').first;
    final decks = jsonDecode(row['decks'] as String) as Map;
    final models = jsonDecode(row['models'] as String) as Map;
    decks.forEach((id, deck) {
      _decks[int.parse('$id')] = '${(deck as Map)['name']}';
    });
    models.forEach((id, model) {
      model as Map;
      int place(Object? item) => (item as Map)['ord'] as int? ?? 0;
      final fields = [...model['flds'] as List]
        ..sort((a, b) => place(a) - place(b));
      _types[int.parse('$id')] = (
        isCloze: model['type'] == 1,
        fields: [for (final field in fields) '${(field as Map)['name']}'],
        templates: {
          for (final template in model['tmpls'] as List)
            place(template): (
              question: '${(template as Map)['qfmt']}',
              answer: '${template['afmt']}',
            ),
        },
      );
    });
  }

  List<FileCard> cards() {
    final reviews = <int, List<({DateTime at, int grade})>>{};
    // Type 4 and up are not answers, such as a changed due date.
    for (final row in _db.select(
      'SELECT id, cid, ease FROM revlog '
      'WHERE ease BETWEEN 1 AND 4 AND type < 4 ORDER BY id',
    )) {
      (reviews[row['cid'] as int] ??= []).add((
        at: DateTime.fromMillisecondsSinceEpoch(row['id'] as int, isUtc: true),
        grade: row['ease'] as int,
      ));
    }
    return [
      for (final row in _db.select(
        'SELECT c.id, c.ord, c.did, c.odid, n.mid, n.flds, n.tags '
        'FROM cards c JOIN notes n ON n.id = c.nid ORDER BY c.nid, c.ord',
      ))
        ?_card(row, reviews[row['id'] as int] ?? const []),
    ];
  }

  FileCard? _card(Row row, List<({DateTime at, int grade})> reviews) {
    final values = '${row['flds']}'.split('\x1f');
    final type = _types[row['mid'] as int];
    final ord = row['ord'] as int;
    // A card in a filtered deck belongs to the one it came from.
    final home = row['odid'] as int;
    final deck = _decks[home == 0 ? row['did'] as int : home] ?? '';
    final tags = '${row['tags']}'.split(' ');
    final topic = deck == 'Default' ? '' : deck.replaceAll('::', ' / ');

    final template = type?.templates[type.isCloze ? 0 : ord];
    var front = '', back = '';
    if (type != null && template != null) {
      final fields = {
        for (final (i, name) in type.fields.indexed)
          if (i < values.length) name: values[i],
      };
      final cloze = type.isCloze ? ord + 1 : null;
      front = textOfHtml(
        _render(template.question, fields, cloze, isAnswer: false),
      );
      back = textOfHtml(
        _render(
          // What follows the line is the answer, without the question again.
          template.answer
              .split(RegExp(r'<hr\s+id="?answer"?\s*/?>'))
              .last
              .replaceAll(RegExp(r'\{\{\s*FrontSide\s*\}\}'), ''),
          fields,
          cloze,
          isAnswer: true,
        ),
      );
    }
    if (front.isEmpty && type?.isCloze != true) {
      // A template that cannot be read. The first two fields are then what
      // matters in nearly every deck.
      front = textOfHtml(values.first);
      back = [
        for (final value in values.skip(1))
          if (textOfHtml(value) case final text when text.isNotEmpty) text,
      ].join('\n');
    }
    if (front.isEmpty) return null;
    return FileCard(
      topic: topic,
      front: front,
      back: back,
      tags: [for (final tag in tags) tag.replaceAll('_', ' ')],
      reviews: reviews,
    );
  }

  static final _section = RegExp(
    r'\{\{([#^])\s*(.+?)\s*\}\}(.*?)\{\{/\s*\2\s*\}\}',
    dotAll: true,
  );

  /// Fills in a template the way Anki does.
  static String _render(
    String template,
    Map<String, String> fields,
    int? cloze, {
    required bool isAnswer,
  }) {
    var text = template;
    // Sections can be inside each other.
    for (var i = 0; i < 10 && _section.hasMatch(text); i++) {
      text = text.replaceAllMapped(_section, (match) {
        final isEmpty = textOfHtml(fields[match[2]] ?? '').isEmpty;
        return isEmpty == (match[1] == '^') ? match[3]! : '';
      });
    }
    return text.replaceAllMapped(RegExp(r'\{\{([^{}]+)\}\}'), (match) {
      final parts = match[1]!.split(':').map((part) => part.trim()).toList();
      final value = fields[parts.last] ?? '';
      // Typing an answer is shown in the answer alone.
      if (parts.contains('type') && !isAnswer) return '';
      return parts.contains('cloze') && cloze != null
          ? _cloze(value, cloze, isAnswer: isAnswer)
          : value;
    });
  }

  static final _gap = RegExp(
    r'\{\{c([\d,]+)::((?:(?!\{\{c\d|\}\}).)*?)(?:::((?:(?!\{\{c\d|\}\}).)*?))?\}\}',
    dotAll: true,
  );

  static String _cloze(String value, int number, {required bool isAnswer}) {
    var text = value;
    var hasGap = false;
    // From the inside out, since gaps can be in gaps.
    for (var i = 0; i < 10 && _gap.hasMatch(text); i++) {
      text = text.replaceAllMapped(_gap, (match) {
        if (!match[1]!.split(',').contains('$number')) return match[2]!;
        hasGap = true;
        if (isAnswer) return match[2]!;
        final hint = match[3] ?? '';
        return hint.isEmpty ? '[…]' : '[$hint]';
      });
    }
    return hasGap || isAnswer ? text : '';
  }
}

/// The top level of a protocol buffer: the texts and numbers by field.
({Map<int, String> texts, Map<int, int> numbers}) _messageOf(Object? value) {
  final texts = <int, String>{};
  final numbers = <int, int>{};
  final bytes = value is List<int> ? value : const <int>[];
  var at = 0;
  int read() {
    var result = 0, shift = 0;
    while (at < bytes.length && shift < 64) {
      final byte = bytes[at++];
      result |= (byte & 0x7f) << shift;
      if (byte < 0x80) break;
      shift += 7;
    }
    return result;
  }

  while (at < bytes.length) {
    final key = read();
    final field = key >> 3;
    switch (key & 7) {
      case 0:
        numbers[field] = read();
      case 1:
        at += 8;
      case 2:
        final length = read();
        if (length < 0 || at + length > bytes.length) {
          return (texts: texts, numbers: numbers);
        }
        texts[field] = utf8.decode(
          bytes.sublist(at, at + length),
          allowMalformed: true,
        );
        at += length;
      case 5:
        at += 4;
      default:
        return (texts: texts, numbers: numbers);
    }
  }
  return (texts: texts, numbers: numbers);
}
