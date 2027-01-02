import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'card_file.dart';
import 'html_text.dart';

const _tables = '''
CREATE TABLE col (id integer primary key, crt integer not null,
  mod integer not null, scm integer not null, ver integer not null,
  dty integer not null, usn integer not null, ls integer not null,
  conf text not null, models text not null, decks text not null,
  dconf text not null, tags text not null);
CREATE TABLE notes (id integer primary key, guid text not null,
  mid integer not null, mod integer not null, usn integer not null,
  tags text not null, flds text not null, sfld integer not null,
  csum integer not null, flags integer not null, data text not null);
CREATE TABLE cards (id integer primary key, nid integer not null,
  did integer not null, ord integer not null, mod integer not null,
  usn integer not null, type integer not null, queue integer not null,
  due integer not null, ivl integer not null, factor integer not null,
  reps integer not null, lapses integer not null, left integer not null,
  odue integer not null, odid integer not null, flags integer not null,
  data text not null);
CREATE TABLE revlog (id integer primary key, cid integer not null,
  usn integer not null, ease integer not null, ivl integer not null,
  lastIvl integer not null, factor integer not null, time integer not null,
  type integer not null);
CREATE TABLE graves (usn integer not null, oid integer not null,
  type integer not null);
CREATE INDEX ix_notes_usn on notes (usn);
CREATE INDEX ix_cards_usn on cards (usn);
CREATE INDEX ix_revlog_usn on revlog (usn);
CREATE INDEX ix_cards_nid on cards (nid);
CREATE INDEX ix_cards_sched on cards (did, queue, due);
CREATE INDEX ix_revlog_cid on revlog (cid);
CREATE INDEX ix_notes_csum on notes (csum);
''';

/// An Anki package (`.apkg`) in the format that every version of Anki opens.
/// Topics become decks, and all cards are new there. [ids] are the cards' own
/// ids, by which Anki knows them again when the file is opened once more.
Uint8List writeAnki(List<FileCard> cards, List<String> ids, DateTime now) {
  final folder = Directory.systemTemp.createTempSync('borrd-anki');
  try {
    final file = File('${folder.path}${Platform.pathSeparator}c.db');
    final db = sqlite3.open(file.path);
    try {
      _fill(db, cards, ids, now);
    } finally {
      db.close();
    }
    return ZipEncoder().encodeBytes(
      Archive()
        ..addFile(ArchiveFile.bytes('collection.anki2', file.readAsBytesSync()))
        ..addFile(ArchiveFile.string('media', '{}')),
    );
  } finally {
    folder.deleteSync(recursive: true);
  }
}

void _fill(Database db, List<FileCard> cards, List<String> ids, DateTime now) {
  // Always the same, so that files from two days share one kind of note.
  const model = 1790000000001;
  final ms = now.millisecondsSinceEpoch, seconds = ms ~/ 1000;
  final names = {
    for (final card in cards)
      card.topic.isEmpty ? 'borrd' : card.topic.replaceAll(' / ', '::'),
  }.toList()..sort();
  final decks = {for (final (i, name) in names.indexed) name: ms + i + 1};

  Map<String, Object?> deck(int id, String name) => {
    'id': id, 'name': name, 'mod': seconds, 'usn': -1, 'conf': 1, 'dyn': 0, //
    'desc': '', 'collapsed': false, 'extendNew': 0, 'extendRev': 0,
    'newToday': [0, 0], 'revToday': [0, 0], 'lrnToday': [0, 0],
    'timeToday': [0, 0],
  };
  Map<String, Object?> field(int ord, String name) => {
    'name': name, 'ord': ord, 'sticky': false, 'rtl': false, //
    'font': 'Arial', 'size': 20, 'media': <Object?>[],
  };

  db
    ..execute(_tables)
    ..execute('BEGIN')
    ..execute(
      'INSERT INTO col VALUES (1, ?, ?, ?, 11, 0, 0, 0, ?, ?, ?, ?, ?)',
      [
        seconds - seconds % Duration.secondsPerDay,
        ms,
        ms,
        jsonEncode({
          'nextPos': cards.length + 1, 'curDeck': 1, 'activeDecks': [1], //
          'curModel': '$model', 'sortType': 'noteFld', 'sortBackwards': false,
          'estTimes': true, 'dueCounts': true, 'newSpread': 0, 'timeLim': 0,
          'addToCur': true, 'collapseTime': 1200,
        }),
        jsonEncode({
          '$model': {
            'id': model, 'name': 'borrd', 'type': 0, 'mod': seconds, //
            'usn': -1, 'sortf': 0, 'did': 1, 'tags': <Object?>[],
            'vers': <Object?>[],
            'req': [
              [
                0,
                'any',
                [0],
              ],
            ],
            'flds': [field(0, 'Front'), field(1, 'Back')],
            'tmpls': [
              {
                'name': 'Card 1', 'ord': 0, 'did': null, 'bqfmt': '', //
                'bafmt': '',
                'qfmt': '{{Front}}',
                'afmt': '{{FrontSide}}\n\n<hr id=answer>\n\n{{Back}}',
              },
            ],
            'css':
                '.card {\n font-family: arial;\n font-size: 20px;\n'
                ' text-align: center;\n}\n',
            'latexPre': '',
            'latexPost': '',
          },
        }),
        jsonEncode({
          '1': deck(1, 'Default'),
          for (final MapEntry(key: name, value: id) in decks.entries)
            '$id': deck(id, name),
        }),
        jsonEncode({
          '1': {
            'id': 1, 'name': 'Default', 'mod': 0, 'usn': 0, 'dyn': false, //
            'maxTaken': 60, 'timer': 0, 'autoplay': true, 'replayq': true,
            'new': {
              'delays': [1, 10],
              'ints': [1, 4, 7],
              'initialFactor': 2500,
              'perDay': 20,
              'order': 1,
              'bury': false,
              'separate': true,
            },
            'rev': {
              'perDay': 200, 'ease4': 1.3, 'ivlFct': 1, 'maxIvl': 36500, //
              'bury': false, 'fuzz': 0.05, 'minSpace': 1,
            },
            'lapse': {
              'delays': [10],
              'mult': 0,
              'minInt': 1,
              'leechFails': 8,
              'leechAction': 0,
            },
          },
        }),
        '{}',
      ],
    );
  final note = db.prepare(
    "INSERT INTO notes VALUES (?, ?, $model, ?, -1, ?, ?, ?, ?, 0, '')",
  );
  final row = db.prepare(
    'INSERT INTO cards VALUES '
    "(?, ?, ?, 0, ?, -1, 0, 0, ?, 0, 0, 0, 0, 0, 0, 0, 0, '')",
  );
  for (final (i, card) in cards.indexed) {
    final id = ms + i;
    final front = htmlOfText(card.front);
    final name = card.topic.isEmpty
        ? 'borrd'
        : card.topic.replaceAll(' / ', '::');
    note.execute([
      id,
      ids[i],
      seconds,
      // Anki ends a tag at a space.
      card.tags.isEmpty
          ? ''
          : ' ${card.tags.map((t) => t.replaceAll(RegExp(r'\s+'), '_')).join(' ')} ',
      '$front\x1f${htmlOfText(card.back)}',
      card.front,
      // The start of a hash, by which Anki finds notes with the same front.
      int.parse(
        '${sha1.convert(utf8.encode(front))}'.substring(0, 8),
        radix: 16,
      ),
    ]);
    row.execute([id, id, decks[name], seconds, i + 1]);
  }
  note.close();
  row.close();
  db.execute('COMMIT');
}
