import 'dart:convert';
import 'dart:typed_data';

import 'anki_read.dart';
import 'card_texts.dart';

/// A card as it is in a file, with names where the store has ids.
class FileCard {
  const FileCard({
    this.topic = '',
    required this.front,
    required this.back,
    this.tags = const [],
    this.reviews = const [],
  });

  /// Empty when the file does not say.
  final String topic;
  final String front, back;
  final List<String> tags;

  /// The reviews it already had elsewhere, with a grade from 1 to 4.
  final List<({DateTime at, int grade})> reviews;

  @override
  String toString() => '$topic: $front = $back $tags ${reviews.length}';
}

class CardFileException implements Exception {
  const CardFileException(this.message);

  /// A sentence that can be shown to the user.
  final String message;

  @override
  String toString() => message;
}

/// The endings of the files that [readCardFile] understands.
const cardFileExtensions = [
  'apkg', 'colpkg', 'csv', 'tsv', 'txt', 'json', 'md', //
];

/// Reads the cards of a file from Anki, Quizlet, a spreadsheet, a text editor
/// or borrd. The content decides what it is, and [name] only helps. Cards
/// without a question are left out.
///
/// Throws a [CardFileException] when there are no cards in it. It can take a
/// while, so run it in another isolate.
List<FileCard> readCardFile(String name, Uint8List bytes) {
  const empty = CardFileException('There are no cards in this file.');
  if (bytes.isEmpty) throw empty;
  final List<FileCard> cards;
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
    cards = readAnki(bytes);
  } else {
    final text = _text(bytes);
    final ending = name.split('.').last.toLowerCase();
    final start = text.trimLeft();
    if (ending == 'json' || start.startsWith('{') || start.startsWith('[{')) {
      cards = readCardJson(text);
    } else if (ending == 'md' || hasCardMarkdown(text)) {
      cards = readCardMarkdown(text);
    } else {
      cards = readCardTable(text);
    }
  }
  final found = [
    for (final card in cards)
      if (card.front.trim().isNotEmpty)
        FileCard(
          topic: card.topic.trim(),
          front: card.front.trim(),
          back: card.back.trim(),
          tags: {
            for (final tag in card.tags)
              if (tag.trim().isNotEmpty) tag.trim(),
          }.toList(),
          reviews: card.reviews,
        ),
  ];
  if (found.isEmpty) throw empty;
  return found;
}

/// Spreadsheets also write UTF-16, and old ones Latin-1.
String _text(Uint8List bytes) {
  if (bytes.length >= 2) {
    final little = bytes[0] == 0xff && bytes[1] == 0xfe;
    if (little || bytes[0] == 0xfe && bytes[1] == 0xff) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
      ]);
    }
  }
  if (bytes.take(2000).contains(0)) {
    throw const CardFileException('borrd cannot read this kind of file.');
  }
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  return text.startsWith('\ufeff') ? text.substring(1) : text;
}
