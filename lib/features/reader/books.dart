import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/book_files.dart';
import '../../platform/files.dart';
import '../../shell/lock_providers.dart' show filesProvider;
import 'epub.dart';

String bookTitle(Book book) =>
    book.title.trim().isEmpty ? 'Untitled book' : book.title;

/// What the file of [book] is called on this device.
String bookFile(Book book) => '${book.id}.${book.kind.name}';

/// The files of books that this device has.
final bookNamesProvider = FutureProvider<Set<String>>(
  (ref) => ref.watch(bookFilesProvider).names(),
);

/// The EPUB in a file of `BookFiles`.
final epubProvider = FutureProvider.autoDispose.family<Epub, String>(
  (ref, name) async =>
      compute(parseEpub, await ref.watch(bookFilesProvider).read(name)),
);

/// A picture in an EPUB: the file of the book, and the path in it.
final epubImageProvider = FutureProvider.autoDispose
    .family<Uint8List?, (String, String)>(
      (ref, image) async => compute(epubImage, (
        await ref.watch(bookFilesProvider).read(image.$1),
        image.$2,
      )),
    );

/// Asks for a PDF or EPUB and adds it to the library. Null when the user
/// cancelled. Throws an exception whose text is for the user.
///
/// With [expected], only the file of that book is taken.
Future<Book?> addBook(WidgetRef ref, {Book? expected}) async {
  final PickedFile? file;
  try {
    file = await ref.read(filesProvider).pick(const ['pdf', 'epub']);
  } on FilesException catch (error) {
    throw BookException(error.message);
  }
  return file == null ? null : storeBook(ref, file, expected: expected);
}

/// Adds [file] to the library, as [addBook] does.
Future<Book> storeBook(WidgetRef ref, PickedFile file, {Book? expected}) async {
  final book = await compute(identifyBook, file);
  if (expected != null && book.id != expected.id) {
    throw BookException(
      'This is another file than the one you added as '
      '"${bookTitle(expected)}".',
    );
  }
  final files = ref.read(bookFilesProvider);
  final repo = ref.read(bookRepoProvider);
  try {
    await files.write(bookFile(book), file.bytes);
  } catch (_) {
    throw const BookException(
      'The book could not be stored. Is there room on this device?',
    );
  }
  final there = repo.get(book.id);
  final added =
      there ?? repo.save(book, message: 'Added the book "${bookTitle(book)}"');
  ref.invalidate(bookNamesProvider);
  return added;
}

/// What is in [file]. Slow: use `compute`. Throws a [BookException].
Book identifyBook(PickedFile file) {
  final bytes = file.bytes;
  final id = '${sha256.convert(bytes)}'.substring(0, 32);
  final dot = file.name.lastIndexOf('.');
  final name = (dot > 0 ? file.name.substring(0, dot) : file.name)
      .replaceAll('_', ' ')
      .trim();
  final start = latin1.decode(bytes.take(1024).toList());
  if (start.contains('%PDF-')) {
    return Book(id: id, title: name, kind: BookKind.pdf);
  }
  if (start.startsWith('PK')) {
    final epub = parseEpub(bytes);
    return Book(
      id: id,
      title: epub.title.isEmpty ? name : epub.title,
      author: epub.author,
      kind: BookKind.epub,
    );
  }
  throw const BookException('This is neither a PDF nor an EPUB file.');
}

/// Removes [book], its marks and its file.
Future<void> deleteBook(WidgetRef ref, Book book) async {
  final marks = ref.read(highlightsProvider);
  final files = ref.read(bookFilesProvider);
  ref.read(reposProvider).commit('Deleted the book "${bookTitle(book)}"', (
    batch,
  ) {
    for (final mark in marks) {
      if (mark.bookId == book.id) batch.delete(mark);
    }
    batch.delete(book);
  });
  try {
    await files.delete(bookFile(book));
  } catch (_) {
    // It is no longer shown, and adding the book again replaces it.
  }
  if (ref.context.mounted) ref.invalidate(bookNamesProvider);
}

/// A text that the user selected, in one or more parts of a book.
typedef Selected = List<(TextPlace, String)>;

/// Where [mark] is in the [text] of its part. The same place as when it was
/// made, or the nearest one with its text. Null when that is gone.
(int, int)? findMark(String text, Highlight mark) {
  final at = mark.place.at, wanted = mark.text;
  if (wanted.isEmpty) return null;
  if (at <= text.length && text.startsWith(wanted, at)) {
    return (at, at + wanted.length);
  }
  int? best;
  for (
    var i = text.indexOf(wanted);
    i >= 0;
    i = text.indexOf(wanted, i + wanted.length)
  ) {
    if (best == null || (i - at).abs() < (best - at).abs()) best = i;
  }
  return best == null ? null : (best, best + wanted.length);
}
