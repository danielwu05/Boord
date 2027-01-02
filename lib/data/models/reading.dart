import '../record.dart';
import 'model.dart';

enum BookKind { pdf, epub }

/// A place in a book: a page of a PDF or a chapter of an EPUB, from 0, and a
/// character of its text.
class TextPlace implements Comparable<TextPlace> {
  const TextPlace([this.part = 0, this.at = 0]);

  final int part, at;

  @override
  int compareTo(TextPlace other) =>
      part != other.part ? part - other.part : at - other.at;

  @override
  bool operator ==(Object other) =>
      other is TextPlace && other.part == part && other.at == at;

  @override
  int get hashCode => Object.hash(part, at);

  @override
  String toString() => '$part:$at';
}

/// A book in the library. Its file stays on the devices it was added to.
class Book extends Model {
  const Book({
    required this.id,
    required this.title,
    this.author = '',
    required this.kind,
    this.place = const TextPlace(),
    this.percent = 0,
    this.readAt,
  });

  factory Book.fromRecord(Record r) => Book(
    id: r.id,
    title: readText(r.fields['title']),
    author: readText(r.fields['author']),
    kind: readEnum(BookKind.values, r.fields['kind'], BookKind.epub),
    place: TextPlace(readInt(r.fields['part']), readInt(r.fields['place'])),
    percent: readInt(r.fields['readPercent'], max: 100),
    readAt: readInstantOrNull(r.fields['readAt']),
  );

  static const typeName = 'book';

  /// Made from the content of the file, so that the same file is the same book
  /// on every device.
  @override
  final String id;
  final String title, author;
  final BookKind kind;

  /// Where the user stopped reading, and how much of the book is before it.
  final TextPlace place;
  final int percent;

  /// When it was last read. Null for a book that was never opened.
  final DateTime? readAt;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'title': title,
    'author': author,
    'kind': kind.name,
    'part': place.part,
    'place': place.at,
    'readPercent': percent,
    'readAt': readAt == null ? null : writeInstant(readAt!),
  };

  Book copyWith({
    String? title,
    String? author,
    BookKind? kind,
    TextPlace? place,
    int? percent,
    Object? readAt = keep,
  }) => Book(
    id: id,
    title: title ?? this.title,
    author: author ?? this.author,
    kind: kind ?? this.kind,
    place: place ?? this.place,
    percent: percent ?? this.percent,
    readAt: orKeep(readAt, this.readAt),
  );
}

/// A passage of a book that the user marked, maybe with a note.
class Highlight extends Model {
  const Highlight({
    required this.id,
    required this.bookId,
    required this.place,
    required this.text,
    this.note = '',
  });

  factory Highlight.fromRecord(Record r) => Highlight(
    id: r.id,
    bookId: readText(r.fields['bookId']),
    place: TextPlace(readInt(r.fields['part']), readInt(r.fields['place'])),
    text: readText(r.fields['text']),
    note: readText(r.fields['note']),
  );

  static const typeName = 'highlight';

  @override
  final String id;
  final String bookId;

  /// Where [text] starts.
  final TextPlace place;
  final String text, note;

  int get end => place.at + text.length;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'bookId': bookId,
    'part': place.part,
    'place': place.at,
    'text': text,
    'note': note,
  };

  Highlight copyWith({
    String? bookId,
    TextPlace? place,
    String? text,
    String? note,
  }) => Highlight(
    id: id,
    bookId: bookId ?? this.bookId,
    place: place ?? this.place,
    text: text ?? this.text,
    note: note ?? this.note,
  );
}
