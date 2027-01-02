import 'dart:convert';

import 'card_file.dart';
import 'html_text.dart';

// Tables: CSV, TSV and plain text from Anki or Quizlet.

/// The rows of a table. Cells can be in quotes, with quotes in them doubled.
List<List<String>> parseTable(String text, String separator) {
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell = StringBuffer();
  }

  void endRow() {
    endCell();
    if (row.any((cell) => cell.trim().isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.toString().trim().isEmpty) {
      cell = StringBuffer();
      quoted = true;
    } else if (c == separator) {
      endCell();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(c);
    }
  }
  endRow();
  return rows;
}

const _fronts = {'front', 'question', 'term', 'q', 'word', 'text'};
const _backs = {'back', 'answer', 'definition', 'a', 'meaning', 'translation'};
const _topics = {'topic', 'deck', 'subject', 'set', 'category'};
const _tags = {'tags', 'tag', 'labels'};

List<FileCard> readCardTable(String text) {
  // The lines with # that Anki writes first.
  final facts = <String, String>{};
  while (true) {
    final line = RegExp(r'^#([a-z ]+):([^\r\n]*)\r?\n?').firstMatch(text);
    if (line == null) break;
    facts[line[1]!] = line[2]!.trim();
    text = text.substring(line.end);
  }
  final separator = switch (facts['separator']?.toLowerCase()) {
    'tab' || '\t' => '\t',
    'comma' || ',' => ',',
    'semicolon' || ';' => ';',
    'pipe' || '|' => '|',
    _ => _separatorOf(text),
  };
  final rows = parseTable(text, separator);
  if (rows.isEmpty) return const [];

  int? placeOf(Set<String> names) {
    final at = rows.first.indexWhere(
      (cell) => names.contains(cell.trim().toLowerCase()),
    );
    return at < 0 ? null : at;
  }

  int? column(String name) {
    final number = int.tryParse(facts['$name column'] ?? '');
    return number == null ? null : number - 1;
  }

  var front = placeOf(_fronts), back = placeOf(_backs);
  final hasTitles = front != null && back != null && front != back;
  final topic = hasTitles ? placeOf(_topics) : column('deck');
  var tags = hasTitles ? placeOf(_tags) : column('tags');
  if (!hasTitles) {
    final special = {topic, tags, column('notetype'), column('guid')};
    final plain = [
      for (var i = 0; i < 20; i++)
        if (!special.contains(i)) i,
    ];
    front = plain[0];
    back = plain[1];
    // Without titles, a third column is usually the tags.
    if (facts.isEmpty && rows.every((row) => row.length == 3)) tags = 2;
  }
  final html = facts['html'] == 'true';
  String cell(List<String> row, int? at) {
    final text = at == null || at >= row.length ? '' : row[at];
    return html ? textOfHtml(text) : text;
  }

  return [
    for (final row in hasTitles ? rows.skip(1) : rows)
      FileCard(
        topic: cell(row, topic).replaceAll('::', ' / '),
        front: cell(row, front),
        back: cell(row, back),
        tags: _splitTags(cell(row, tags)),
      ),
  ];
}

/// With commas or semicolons a tag can have spaces in it.
List<String> _splitTags(String text) =>
    text.split(text.contains(RegExp('[,;]')) ? RegExp('[,;]') : RegExp(r'\s+'));

/// The one that splits the first lines into the same number of cells, and
/// more than one.
String _separatorOf(String text) {
  final start = text.length > 5000 ? text.substring(0, 5000) : text;
  var best = ',', most = 0.0;
  for (final separator in ['\t', ';', ',', '|']) {
    final rows = parseTable(start, separator).take(20).toList();
    if (rows.length > 1 && start.length < text.length) rows.removeLast();
    if (rows.isEmpty) continue;
    final wide = rows.where((row) => row.length > 1).length / rows.length;
    final same =
        rows.where((row) => row.length == rows.first.length).length /
        rows.length;
    final score = wide * (1 + same);
    if (score > most + 1e-9) {
      best = separator;
      most = score;
    }
  }
  return best;
}

String writeCardTable(List<FileCard> cards, {String separator = ','}) {
  String cell(String text) =>
      text.contains(RegExp('["\n\r]')) ||
          text.contains(separator) ||
          text != text.trim()
      ? '"${text.replaceAll('"', '""')}"'
      : text;
  return [
    ['Front', 'Back', 'Topic', 'Tags'],
    for (final card in cards)
      [card.front, card.back, card.topic, card.tags.join(', ')],
  ].map((row) => '${row.map(cell).join(separator)}\r\n').join();
}

/// One card a line, as Quizlet takes it: no titles, topics or tags, and line
/// breaks become spaces.
String writeCardLines(List<FileCard> cards) {
  String line(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return cards
      .map((card) => '${line(card.front)}\t${line(card.back)}\n')
      .join();
}

// JSON.

String writeCardJson(List<FileCard> cards) =>
    '${const JsonEncoder.withIndent('  ').convert({
      'format': 'borrd cards',
      'version': 1,
      'cards': [
        for (final card in cards) {'front': card.front, 'back': card.back, if (card.topic.isNotEmpty) 'topic': card.topic, if (card.tags.isNotEmpty) 'tags': card.tags},
      ],
    })}\n';

/// Also takes a plain list of objects with the usual names.
List<FileCard> readCardJson(String text) {
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    throw const CardFileException('This JSON file is damaged.');
  }
  final list = data is Map ? data['cards'] : data;
  if (list is! List) return const [];
  Object? find(Map<Object?, Object?> card, Set<String> names) {
    for (final MapEntry(:key, :value) in card.entries) {
      if (names.contains('$key'.toLowerCase())) return value;
    }
    return null;
  }

  String read(Object? value) => value is String || value is num ? '$value' : '';
  return [
    for (final card in list)
      if (card is Map)
        FileCard(
          topic: read(find(card, _topics)),
          front: read(find(card, _fronts)),
          back: read(find(card, _backs)),
          tags: switch (find(card, _tags)) {
            final List<Object?> tags => [for (final tag in tags) read(tag)],
            final tags => _splitTags(read(tags)),
          },
        ),
  ];
}

// Markdown: a heading for each topic, and under it lines with Q: and A:.

final _question = RegExp(r'^\s*(?:[-*]\s+)?\**Q(?:uestion)?\s*:\**\s*');
final _answer = RegExp(r'^\s*(?:[-*]\s+)?\**A(?:nswer)?\s*:\**\s*');
final _tagLine = RegExp(r'^\s*Tags:\s*', caseSensitive: false);

bool hasCardMarkdown(String text) {
  final lines = const LineSplitter().convert(text);
  return lines.any(_question.hasMatch) && lines.any(_answer.hasMatch);
}

List<FileCard> readCardMarkdown(String text) {
  final cards = <FileCard>[];
  var topic = '';
  List<String>? front, back;
  var tags = <String>[];
  void end() {
    if (front case final front?) {
      cards.add(
        FileCard(
          topic: topic,
          front: _unescape(front),
          back: _unescape(back ?? const []),
          tags: tags,
        ),
      );
    }
    front = back = null;
    tags = [];
  }

  for (final line in const LineSplitter().convert(text)) {
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line);
    if (heading != null) {
      end();
      topic = heading[1]!.trim();
    } else if (_question.firstMatch(line) case final match?) {
      end();
      front = [line.substring(match.end)];
    } else if (_answer.firstMatch(line) case final match?
        when front != null && back == null) {
      back = [line.substring(match.end)];
    } else if (_tagLine.firstMatch(line) case final match? when back != null) {
      tags = _splitTags(line.substring(match.end));
    } else {
      (back ?? front)?.add(line);
    }
  }
  end();
  return cards;
}

String writeCardMarkdown(List<FileCard> cards) {
  final byTopic = <String, List<FileCard>>{};
  for (final card in cards) {
    (byTopic[card.topic] ??= []).add(card);
  }
  final out = StringBuffer();
  // Cards without a topic first, as there is no heading that ends one.
  for (final topic
      in byTopic.keys.toList()
        ..sort((a, b) => a.isEmpty ? -1 : (b.isEmpty ? 1 : 0))) {
    if (topic.isNotEmpty) out.write('# ${topic.replaceAll('\n', ' ')}\n\n');
    for (final card in byTopic[topic]!) {
      out.write('Q: ${_escape(card.front)}\nA: ${_escape(card.back)}\n');
      if (card.tags.isNotEmpty) out.write('Tags: ${card.tags.join(', ')}\n');
      out.write('\n');
    }
  }
  return out.toString();
}

/// Lines within a card that would look like the start of something else.
final _special = RegExp(
  r'^(\\*)(#{1,6}\s|\s*(?:[-*]\s+)?\**[QA](?:uestion|nswer)?\s*:|\s*Tags:)',
  multiLine: true,
  caseSensitive: false,
);

String _escape(String text) {
  final [first, ...rest] = text.split('\n');
  return [
    first,
    for (final line in rest) _special.hasMatch(line) ? '\\$line' : line,
  ].join('\n');
}

String _unescape(List<String> lines) => [
  for (final line in lines)
    line.startsWith(r'\') && _special.hasMatch(line.substring(1))
        ? line.substring(1)
        : line,
].join('\n').trim();
