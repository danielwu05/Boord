import 'dart:convert';
import 'dart:typed_data';

import 'package:borrd/features/mail/mail_content.dart';
import 'package:flutter_test/flutter_test.dart';

MailContent _parse(String raw) =>
    parseMail(Uint8List.fromList(utf8.encode(raw.replaceAll('\n', '\r\n'))));

void main() {
  test('text, HTML, pictures, files and an invitation', () {
    final content = _parse('''
From: a@example.com
Subject: x
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary="m"

--m
Content-Type: multipart/alternative; boundary="a"

--a
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: quoted-printable

Gr=C3=BC=C3=9Fe
--a
Content-Type: text/html; charset=utf-8

<p>Hi <img src="cid:p1"></p>
--a
Content-Type: text/calendar; method=REQUEST

BEGIN:VCALENDAR
END:VCALENDAR
--a--
--m
Content-Type: image/png
Content-ID: <p1>
Content-Transfer-Encoding: base64

AQID
--m
Content-Type: application/pdf
Content-Disposition: attachment; filename="../../etc/notes.pdf"
Content-Transfer-Encoding: base64

BAUG
--m--
''');
    expect(content.text, 'Grüße');
    expect(content.html, contains('<p>Hi'));
    expect(content.calendar, contains('BEGIN:VCALENDAR'));
    expect(content.pictures['p1'], [1, 2, 3]);
    expect(content.files.single.name, 'notes.pdf');
    expect(content.files.single.bytes, [4, 5, 6]);
  });

  test('the text of an email that is only HTML', () {
    final content = _parse('''
From: a@example.com
Content-Type: text/html; charset=utf-8

<html><head><style>p{color:red}</style></head>
<body><p>Due &amp; paid</p><div>20 January</div></body></html>
''');
    final lines = [
      for (final line in mailText(content).split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    expect(lines, ['Due & paid', '20 January']);
  });

  test('damaged emails give something and do not throw', () {
    for (final raw in [
      '',
      'nonsense',
      'Content-Type: multipart/mixed; boundary="b"\n\n--b\n',
      'Content-Type: ;;;\n\ntext',
      'Content-Type: image/png\nContent-Transfer-Encoding: base64\n\n%%%',
    ]) {
      expect(() => _parse(raw), returnsNormally, reason: raw);
    }
  });
}
