import 'dart:io';

import 'package:borrd/features/mail/mail_content.dart';
import 'package:borrd/platform/mail_server.dart';
import 'package:flutter_test/flutter_test.dart';

/// Against a real mail server, with an inbox that holds something and may be
/// changed: `MAIL_TEST=user:password@host:port flutter test ...`.
void main() {
  final target = RegExp(r'^(.+?):(.+)@(.+):(\d+)$')
      .firstMatch(Platform.environment['MAIL_TEST'] ?? '');

  test('an inbox is read, marked, searched and emptied', () async {
    const server = ImapServer();
    MailLogin login({String? password, int? port, bool startTls = false}) =>
        MailLogin(
          user: target![1]!,
          password: password ?? target[2]!,
          host: target[3]!,
          port: port ?? int.parse(target[4]!),
          startTls: startTls,
        );
    await server.check(login());
    await expectLater(
      server.check(login(password: 'wrong')),
      throwsA(isA<MailException>().having((e) => e.isLogin, 'isLogin', true)),
    );

    final news = await server.look(login());
    expect(news.isFresh, isTrue);
    for (final head in news.added) {
      final content = parseMail(await server.read(login(), head.uid));
      // ignore: avoid_print
      print(
        '${head.uid} ${head.at} ${head.sender} <${head.address}> '
        '${head.subject} seen=${head.seen} files=${head.hasFiles} | '
        '${content.text.replaceAll('\n', '/')} | html ${content.html?.length} '
        '| ${content.files.map((f) => '${f.name} ${f.bytes.length}')} '
        '| ${content.pictures.keys} | invited ${content.calendar != null}',
      );
      expect(mailText(content), isNotEmpty);
    }
    final uids = [for (final head in news.added) head.uid]..sort();
    final last = uids.last;
    Future<MailNews> again() => server.look(
      login(),
      validity: news.validity,
      known: (uids.first, uids.last),
    );
    await server.mark(login(), last, seen: true, flagged: true);
    var later = await again();
    expect(later.isFresh, isFalse);
    expect(later.added, isEmpty);
    expect(later.flags.keys.toSet(), uids.toSet());
    expect(later.flags[last], (true, true));
    await server.mark(login(), last, seen: false);
    later = await again();
    expect(later.flags[last], (false, true));

    final word = news.added.last.subject.split(' ').first;
    expect(
      (await server.search(login(), '$word"')).map((h) => h.uid),
      contains(news.added.last.uid),
    );
    expect(await server.search(login(), 'nowhere-to-be-found'), isEmpty);
    expect(
      (await server.older(login(), last)).map((h) => h.uid),
      uids.reversed.skip(1),
    );

    await server.move(login(), last, MailPlace.archive);
    await server.move(login(), uids.first, MailPlace.trash);
    later = await again();
    expect(later.flags.keys.toSet(), {...uids}..removeAll([last, uids.first]));
  }, skip: target == null ? 'Needs MAIL_TEST' : false);
}
