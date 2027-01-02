import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as html;
import 'package:html/parser.dart' show parseFragment, parse;
import 'package:xml/xml.dart';

/// Why a book cannot be read, in a sentence for the user.
class BookException implements Exception {
  const BookException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The text of an EPUB, without the looks its makers gave it.
class Epub {
  Epub({
    required this.title,
    required this.author,
    required this.parts,
    required this.contents,
  });

  final String title, author;
  final List<EpubPart> parts;
  final List<EpubEntry> contents;

  late final _starts = () {
    var sum = 0;
    return [
      for (final part in parts) (sum += part.text.length) - part.text.length,
    ];
  }();

  late final _length = parts.fold(0, (sum, p) => sum + p.text.length);

  /// How much of the book is before the character [at] of a part, from 0 to 1.
  double share(int part, int at) =>
      _length == 0 ? 0 : ((_starts[part] + at) / _length).clamp(0, 1);

  /// What to call a part: the last heading of the contents up to there.
  String nameOf(int part) {
    String? name;
    for (final entry in contents) {
      if (entry.part <= part) name = entry.title;
    }
    return name ?? 'Part ${part + 1}';
  }
}

/// A line of the table of contents.
class EpubEntry {
  const EpubEntry(this.title, this.part, this.at, this.depth);

  final String title;
  final int part, at, depth;
}

/// One file of the book, mostly a chapter.
class EpubPart {
  EpubPart(this.blocks, this.anchors);

  final List<EpubBlock> blocks;

  /// The block that each id of the file is in.
  final Map<String, int> anchors;

  /// The text of all blocks, with a line break after each.
  late final text = blocks.map((b) => '${b.text}\n').join();

  /// Where each block starts in [text].
  late final starts = () {
    var sum = 0;
    return [
      for (final b in blocks) (sum += b.text.length + 1) - b.text.length - 1,
    ];
  }();

  /// The block with the character [at].
  int blockAt(int at) {
    var low = 0;
    for (var high = blocks.length - 1; low < high;) {
      final middle = (low + high + 1) ~/ 2;
      starts[middle] <= at ? low = middle : high = middle - 1;
    }
    return low;
  }
}

enum EpubKind { text, heading, quote, item, code, image, rule }

class EpubBlock {
  const EpubBlock(
    this.kind,
    this.text, {
    this.level = 0,
    this.runs = const [],
    this.image,
  });

  final EpubKind kind;

  /// What an image shows, if the book says so.
  final String text;

  /// From 1 for the biggest heading, and how deep an item of a list is.
  final int level;

  /// The parts of [text] that look different.
  final List<EpubRun> runs;

  /// The path of the picture in the file.
  final String? image;
}

class EpubRun {
  const EpubRun(this.start, this.end, {this.bold = false, this.italic = false});

  final int start, end;
  final bool bold, italic;
}

/// No chapter or picture is this big. It keeps a harmful file from filling the
/// memory.
const _mostBytes = 64 << 20;

/// Reads an EPUB. Slow: use `compute`. Throws a [BookException].
Epub parseEpub(Uint8List bytes) {
  try {
    return _Reader(ZipDecoder().decodeBytes(bytes)).read();
  } on BookException {
    rethrow;
  } catch (_) {
    throw const BookException('This EPUB file is damaged.');
  }
}

/// The picture at [request]`.$2` in an EPUB, or null. Slow: use `compute`.
Uint8List? epubImage((Uint8List, String) request) {
  try {
    return _bytes(ZipDecoder().decodeBytes(request.$1), request.$2);
  } catch (_) {
    return null;
  }
}

Uint8List? _bytes(Archive zip, String path) {
  final file = zip.findFile(path);
  if (file == null || file.size > _mostBytes) return null;
  return file.readBytes();
}

class _Reader {
  _Reader(this._zip);

  final Archive _zip;

  String? _text(String path) {
    final bytes = _bytes(_zip, path);
    if (bytes == null) return null;
    if (bytes.length > 1 && bytes[0] == 0xff && bytes[1] == 0xfe ||
        bytes.length > 1 && bytes[0] == 0xfe && bytes[1] == 0xff) {
      final little = bytes[0] == 0xff;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
      ]);
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    return text.startsWith('\ufeff') ? text.substring(1) : text;
  }

  XmlDocument? _xml(String path) {
    final text = _text(path);
    if (text == null) return null;
    try {
      return XmlDocument.parse(
        text,
        entityMapping: const XmlDefaultEntityMapping.html5(),
      );
    } on XmlException {
      return null;
    }
  }

  Epub read() {
    final root = _xml('META-INF/container.xml')
        ?._all('rootfile')
        .firstOrNull
        ?.getAttribute('full-path');
    final package = root == null ? null : _xml(root);
    if (root == null || package == null) {
      throw const BookException('This is not an EPUB file, or it is damaged.');
    }
    // Only fonts may be scrambled. Anything else is copy protection.
    final locked = _xml('META-INF/encryption.xml')
        ?._all('CipherReference')
        .map((e) => e.getAttribute('URI') ?? '')
        .any((path) => RegExp(r'\.x?html?$').hasMatch(path.toLowerCase()));
    if (locked ?? false) {
      throw const BookException(
        'This book is copy protected, so only the app of its shop can open it.',
      );
    }

    final items = <String, (String path, XmlElement item)>{
      for (final item in package._all('item'))
        if ((item.getAttribute('id'), item.getAttribute('href')) case (
          final id?,
          final href?,
        ))
          id: (_join(root, href).$1, item),
    };
    final parts = <EpubPart>[];
    final numbers = <String, int>{};
    for (final ref in package._all('itemref')) {
      final path = items[ref.getAttribute('idref')]?.$1;
      if (path == null || numbers.containsKey(path)) continue;
      final text = _text(path);
      if (text == null) continue;
      final part = _BlockMaker(path).make(text);
      if (part.blocks.isEmpty) continue;
      numbers[path] = parts.length;
      parts.add(part);
    }
    if (parts.isEmpty) {
      throw const BookException('There is no text in this book.');
    }

    String fact(String name) =>
        _clean(package._all(name).firstOrNull?.innerText ?? '');
    return Epub(
      title: fact('title'),
      author: package
          ._all('creator')
          .map((e) => _clean(e.innerText))
          .where((name) => name.isNotEmpty)
          .join(', '),
      parts: parts,
      contents: _contents(items.values, parts, numbers),
    );
  }

  List<EpubEntry> _contents(
    Iterable<(String, XmlElement)> items,
    List<EpubPart> parts,
    Map<String, int> numbers,
  ) {
    final found = <EpubEntry>[];
    void add(String from, String title, String? href, int depth) {
      final name = _clean(title);
      if (href == null || name.isEmpty) return;
      final (path, anchor) = _join(from, href);
      final part = numbers[path];
      if (part == null) return;
      final block = min(
        parts[part].anchors[anchor] ?? 0,
        parts[part].blocks.length - 1,
      );
      found.add(EpubEntry(name, part, parts[part].starts[block], depth));
    }

    for (final (path, item) in items) {
      if (!'${item.getAttribute('properties')}'.split(' ').contains('nav')) {
        continue;
      }
      final page = parse(_open(_text(path) ?? ''));
      final navs = page.querySelectorAll('nav');
      final nav =
          navs.where((n) => n.attributes['epub:type'] == 'toc').firstOrNull ??
          navs.firstOrNull;
      for (final link in nav?.querySelectorAll('a') ?? const <html.Element>[]) {
        var depth = -1;
        for (html.Element? up = link; up != null && up != nav; up = up.parent) {
          if (up.localName == 'ol') depth++;
        }
        add(path, link.text, link.attributes['href'], depth < 0 ? 0 : depth);
      }
    }
    if (found.isEmpty) {
      for (final (path, item) in items) {
        if (item.getAttribute('media-type') != 'application/x-dtbncx+xml') {
          continue;
        }
        for (final point in _xml(path)?._all('navPoint') ?? <XmlElement>[]) {
          final parts = point.childElements;
          final label = parts.where((e) => e.localName == 'navLabel');
          final target = parts.where((e) => e.localName == 'content');
          add(
            path,
            label.firstOrNull?.innerText ?? '',
            target.firstOrNull?.getAttribute('src'),
            point.ancestorElements
                .where((e) => e.localName == 'navPoint')
                .length,
          );
        }
      }
    }
    if (found.isEmpty) {
      for (final (i, part) in parts.indexed) {
        for (final (j, block) in part.blocks.indexed) {
          if (block.kind != EpubKind.heading || block.level > 2) continue;
          found.add(
            EpubEntry(_clean(block.text), i, part.starts[j], block.level - 1),
          );
        }
      }
    }
    return found;
  }
}

extension on XmlNode {
  /// The elements called [name], whatever their namespace.
  Iterable<XmlElement> _all(String name) =>
      descendantElements.where((e) => e.localName == name);
}

String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The path of [href] as seen from the file [from], and what follows its `#`.
(String, String?) _join(String from, String href) {
  final hash = href.indexOf('#');
  var path = hash < 0 ? href : href.substring(0, hash);
  String? anchor = hash < 0 ? null : href.substring(hash + 1);
  try {
    path = Uri.decodeComponent(path);
    anchor = anchor == null ? null : Uri.decodeComponent(anchor);
  } on ArgumentError {
    // It has a percent sign of its own.
  }
  if (path.isEmpty) return (from, anchor);
  final steps = path.startsWith('/')
      ? <String>[]
      : (from.split('/')..removeLast());
  for (final step in path.split('/')) {
    switch (step) {
      case '' || '.':
        break;
      case '..':
        if (steps.isNotEmpty) steps.removeLast();
      default:
        steps.add(step);
    }
  }
  return (steps.join('/'), anchor);
}

/// HTML has no `<a/>`, which EPUB allows: it would stay open to the end.
String _open(String xhtml) => xhtml.replaceAllMapped(
  RegExp(r'<([a-zA-Z][\w:.-]*)((?:\s[^<>]*?)?)/>'),
  (m) => _empty.contains(m[1]!.toLowerCase())
      ? m[0]!
      : '<${m[1]}${m[2]}></${m[1]}>',
);

const _empty = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'source', 'track', 'wbr', 'image',
};

/// Turns a chapter into blocks.
class _BlockMaker {
  _BlockMaker(this._path);

  final String _path;
  final _blocks = <EpubBlock>[];
  final _anchors = <String, int>{};
  final _text = StringBuffer();

  /// The last character of [_text].
  var _last = '';
  final _runs = <EpubRun>[];
  var _kind = EpubKind.text;
  var _level = 0;

  static const _skipped = {
    'head', 'script', 'style', 'template', 'rt', 'rp', 'audio', 'video', //
    'title', 'math',
  };
  static const _inline = {
    'a', 'abbr', 'b', 'bdi', 'bdo', 'big', 'cite', 'code', 'del', 'dfn', //
    'em', 'font', 'i', 'ins', 'kbd', 'mark', 'q', 'rb', 'ruby', 's', //
    'samp', 'small', 'span', 'strong', 'sub', 'sup', 'time', 'tt', 'u', //
    'var', 'wbr', 'label', 'acronym', 'strike',
  };

  EpubPart make(String source) {
    final page = parse(_open(source));
    _children(page.body ?? parseFragment(''), false, false);
    _flush();
    return EpubPart(_blocks, _anchors);
  }

  void _flush() {
    final raw = '$_text';
    _text.clear();
    _last = '';
    final runs = [..._runs];
    _runs.clear();
    final isCode = _kind == EpubKind.code;
    final text = isCode ? raw.trimRight() : raw.trim();
    if (text.trim().isEmpty) return;
    final cut = isCode ? 0 : raw.length - raw.trimLeft().length;
    _blocks.add(
      EpubBlock(
        _kind,
        text,
        level: _level,
        runs: [
          for (final run in runs)
            if ((
                  (run.start - cut).clamp(0, text.length),
                  (run.end - cut).clamp(0, text.length),
                )
                case (final start, final end) when start < end)
              EpubRun(start, end, bold: run.bold, italic: run.italic),
        ],
      ),
    );
  }

  void _children(html.Node node, bool bold, bool italic) {
    for (final child in node.nodes) {
      if (child is html.Text) {
        _add(child.data, bold, italic);
      } else if (child is html.Element) {
        _element(child, bold, italic);
      }
    }
  }

  void _add(String data, bool bold, bool italic) {
    var text = data;
    if (_kind != EpubKind.code) {
      text = text.replaceAll(RegExp('[ \t\r\n\f]+'), ' ');
      if (text.startsWith(' ') && const {'', ' ', '\n'}.contains(_last)) {
        text = text.substring(1);
      }
    }
    if (text.isEmpty) return;
    final start = _text.length;
    _text.write(text);
    _last = text[text.length - 1];
    if (bold || italic) {
      _runs.add(EpubRun(start, _text.length, bold: bold, italic: italic));
    }
  }

  void _element(html.Element e, bool bold, bool italic) {
    final tag = e.localName ?? '';
    if (_skipped.contains(tag)) return;
    if (!_inline.contains(tag) && tag != 'br') _flush();
    for (final id in [e.id, if (tag == 'a') e.attributes['name'] ?? '']) {
      // The block that is being made, or the next one.
      if (id.isNotEmpty) _anchors.putIfAbsent(id, () => _blocks.length);
    }
    switch (tag) {
      case 'br':
        _text.write('\n');
        _last = '\n';
      case 'hr':
        _blocks.add(const EpubBlock(EpubKind.rule, ''));
      case 'img' || 'image':
        final href =
            e.attributes['src'] ??
            e.attributes['href'] ??
            e.attributes['xlink:href'] ??
            e.attributes.entries
                .where((a) => '${a.key}'.endsWith('href'))
                .firstOrNull
                ?.value;
        if (href == null || href.contains(':')) return;
        _blocks.add(
          EpubBlock(
            EpubKind.image,
            _clean(e.attributes['alt'] ?? ''),
            image: _join(_path, href).$1,
          ),
        );
      case 'td' || 'th':
        if (_text.isNotEmpty) _add('  ', false, false);
        _children(e, bold || tag == 'th', italic);
      case _ when _inline.contains(tag):
        _children(
          e,
          bold || tag == 'b' || tag == 'strong',
          italic || const {'i', 'em', 'cite', 'dfn', 'var'}.contains(tag),
        );
      default:
        final (kind, level) = (_kind, _level);
        switch (tag) {
          case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
            _kind = EpubKind.heading;
            _level = int.parse(tag[1]);
          case 'blockquote':
            _kind = EpubKind.quote;
          case 'pre':
            _kind = EpubKind.code;
          case 'li':
            _level = _kind == EpubKind.item ? _level + 1 : 1;
            _kind = EpubKind.item;
        }
        _children(e, bold, italic);
        _flush();
        _kind = kind;
        _level = level;
    }
  }
}
