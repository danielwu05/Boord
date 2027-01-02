import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart';
import 'package:html/parser.dart' show parseFragment;

/// An email as it can be shown.
class MailContent {
  const MailContent({
    this.html,
    this.text = '',
    this.pictures = const {},
    this.files = const [],
    this.calendar,
  });

  final String? html;

  /// The same without looks, or empty.
  final String text;

  /// Those that the HTML refers to, by their `cid`.
  final Map<String, Uint8List> pictures;
  final List<MailFile> files;

  /// An invitation, as an iCalendar file.
  final String? calendar;
}

class MailFile {
  const MailFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

/// The text of an email, also of one that is only HTML.
String mailText(MailContent content) {
  if (content.text.isNotEmpty || content.html == null) return content.text;
  final lines = content.html!
      .replaceAll(
        RegExp(
          r'<(style|script|head)\b.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(
        RegExp(r'<(br|/p|/div|/tr|/li|/h\d)\b[^>]*>', caseSensitive: false),
        '\n',
      );
  return parseFragment(lines).text ?? '';
}

/// Reads an email as it was sent. Slow: use `compute`.
MailContent parseMail(Uint8List raw) {
  final message = MimeMessage.parseFromData(raw);
  String? html, calendar;
  final text = StringBuffer();
  final pictures = <String, Uint8List>{};
  final files = <MailFile>[];
  void add(MimePart part, int depth) {
    final children = part.parts;
    if (children != null && children.isNotEmpty) {
      if (depth > 20) return;
      for (final child in children) {
        add(child, depth + 1);
      }
      return;
    }
    final type = part.mediaType;
    String? name;
    try {
      name = part.decodeFileName();
    } catch (_) {
      // It gets another name below.
    }
    final isFile =
        part.getHeaderContentDisposition()?.disposition ==
        ContentDisposition.attachment;
    if (type.sub == MediaSubtype.textCalendar) {
      calendar ??= part.decodeContentText();
      if (!isFile) return;
    }
    if (type.isText && !isFile && name == null) {
      final content = part.decodeContentText() ?? '';
      if (type.sub == MediaSubtype.textHtml) {
        html = '${html ?? ''}$content';
      } else {
        text.write(content);
      }
      return;
    }
    final bytes = part.decodeContentBinary();
    if (bytes == null) return;
    final cid = part.getHeaderValue('content-id');
    if (cid != null && type.isImage && !isFile) {
      pictures[cid.replaceAll(RegExp('[<>]'), '').trim()] = bytes;
      return;
    }
    // A name from outside never leads to another folder.
    final safe = (name ?? '').split(RegExp(r'[/\\]')).last.trim();
    files.add(
      MailFile(safe.isEmpty ? 'File ${files.length + 1}' : safe, bytes),
    );
  }

  add(message, 0);
  return MailContent(
    html: (html ?? '').trim().isEmpty ? null : html,
    text: '$text'.replaceAll('\r\n', '\n').trim(),
    pictures: pictures,
    files: files,
    calendar: calendar,
  );
}
